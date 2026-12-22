package brightness

import (
	"errors"
	"fmt"
	"sort"
	"strings"
	"time"

	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/duxlabs-dev/dux-shell/core/internal/server/pubsub"
)

func NewManager() (*Manager, error) {
	return NewManagerWithOptions(false)
}

func NewManagerWithOptions(exponential bool) (*Manager, error) {
	m := &Manager{
		stopChan:          make(chan struct{}),
		exponential:       exponential,
		subscribers:       pubsub.Broker[State]{BufSize: 16},
		updateSubscribers: pubsub.Broker[DeviceUpdate]{BufSize: 16},
	}

	go m.initLogind()
	go m.initNative()
	go m.initDDC()

	return m, nil
}

func (m *Manager) initLogind() {
	log.Debug("Initializing logind backend...")
	logind, err := NewLogindBackend()
	if err != nil {
		log.Infof("Logind backend not available: %v", err)
		log.Info("Will use direct sysfs access for brightness control")
		return
	}

	m.logindBackend = logind
	m.logindReady = true
	log.Info("Logind backend initialized - will use for brightness control")
}

func (m *Manager) initDDC() {
	defer func() {
		m.ddcSettled.Store(true)
		m.updateState()
	}()

	ddc, err := newDDCBackend(m.updateState)
	switch {
	case errors.Is(err, errDDCDisabled):
		log.Info("DDC backend disabled via DMS_NO_DDC")
		return
	case err != nil:
		log.Debugf("Failed to initialize DDC backend: %v", err)
		return
	}

	m.ddcBackend = ddc
	m.ddcReady = true
	log.Info("DDC backend initialized")
}

func (m *Manager) Rescan() {
	log.Debug("Rescanning brightness devices...")

	if m.ddcReady && m.ddcBackend != nil {
		if err := m.ddcBackend.ForceRescan(); err != nil {
			log.Debugf("DDC force rescan failed: %v", err)
		}
	}

	if m.nativeReady && m.nativeBackend != nil {
		if err := m.nativeBackend.Rescan(); err != nil {
			log.Debugf("Native backend rescan failed: %v", err)
		}
	}

	m.updateState()
}

func sortDevices(devices []Device) {
	sort.Slice(devices, func(i, j int) bool {
		classOrder := map[DeviceClass]int{
			ClassBacklight: 0,
			ClassDDC:       1,
			ClassSoftware:  2,
			ClassLED:       3,
		}

		orderI := classOrder[devices[i].Class]
		orderJ := classOrder[devices[j].Class]

		if orderI != orderJ {
			return orderI < orderJ
		}

		return devices[i].Name < devices[j].Name
	})
}

func stateChanged(old, new State) bool {
	if len(old.Devices) != len(new.Devices) {
		return true
	}

	oldMap := make(map[string]Device)
	for _, d := range old.Devices {
		oldMap[d.ID] = d
	}

	for _, newDev := range new.Devices {
		oldDev, exists := oldMap[newDev.ID]
		if !exists {
			return true
		}
		if oldDev.Current != newDev.Current || oldDev.Max != newDev.Max || oldDev.Min != newDev.Min || oldDev.CurrentPercent != newDev.CurrentPercent {
			return true
		}
	}

	return false
}

func (m *Manager) updateState() {
	allDevices := make([]Device, 0)

	if m.nativeReady && m.nativeBackend != nil {
		devices, err := m.nativeBackend.GetDevices()
		if err != nil {
			log.Debugf("Failed to get native backend devices: %v", err)
		}
		if err == nil {
			allDevices = append(allDevices, devices...)
		}
	}

	if m.ddcReady && m.ddcBackend != nil {
		devices, err := m.ddcBackend.GetDevices()
		if err != nil {
			log.Debugf("Failed to get DDC devices: %v", err)
		}
		if err == nil {
			allDevices = append(allDevices, devices...)
		}
	}

	allDevices = append(allDevices, m.softwareDevices(allDevices)...)
	sortDevices(allDevices)

	m.stateMutex.Lock()
	oldState := m.state
	newState := State{Devices: allDevices}

	if !stateChanged(oldState, newState) {
		m.stateMutex.Unlock()
		return
	}

	m.state = newState
	m.stateMutex.Unlock()
	log.Debugf("State changed, notifying subscribers")
	m.NotifySubscribers()
}

func (m *Manager) deviceMin(dev Device) int {
	if m.sysfsBackend != nil {
		if sysfsDev, err := m.sysfsBackend.GetDevice(dev.ID); err == nil {
			return max(0, sysfsDev.minValue)
		}
	}
	if dev.Class == ClassBacklight || dev.Class == ClassDDC {
		if dev.Min > 0 {
			return dev.Min
		}
		return 1
	}
	return max(0, dev.Min)
}

func (m *Manager) sysfsPercentForDevice(dev Device, raw int, minFloor int, exponential bool, exponent float64) int {
	if m.sysfsBackend != nil {
		if sysfsDev, err := m.sysfsBackend.GetDevice(dev.ID); err == nil {
			return m.sysfsBackend.ValueToPercentWithExponent(raw, sysfsDev, exponential, exponent)
		}
	}
	var sb SysfsBackend
	return sb.ValueToPercentWithExponent(raw, &sysfsDevice{
		class:         dev.Class,
		maxBrightness: dev.Max,
		minValue:      minFloor,
	}, exponential, exponent)
}

func (m *Manager) previewDeviceState(dev Device, value int, useRaw bool, exponential bool, exponent float64) (int, int) {
	switch dev.Class {
	case ClassSoftware:
		clamped := min(max(value, 0), 100)
		return clamped, clamped
	case ClassDDC:
		if dev.Max <= 0 {
			return dev.Current, min(max(value, 0), 100)
		}
		var raw int
		if useRaw {
			raw = min(max(value, 1), dev.Max)
		} else {
			raw = ddcRawFromPercentWithExponent(value, dev.Max, exponential, exponent)
		}
		return raw, ddcPercentFromRaw(raw, dev.Max)
	default:
		minFloor := m.deviceMin(dev)
		var raw int
		if m.sysfsBackend != nil {
			if sysfsDev, err := m.sysfsBackend.GetDevice(dev.ID); err == nil {
				if useRaw {
					raw = min(max(value, sysfsDev.minValue), sysfsDev.maxBrightness)
				} else {
					raw = m.sysfsBackend.PercentToValueWithExponent(value, sysfsDev, exponential, exponent)
				}
				return raw, m.sysfsPercentForDevice(dev, raw, minFloor, false, exponent)
			}
		}
		tmp := &sysfsDevice{class: dev.Class, maxBrightness: dev.Max, minValue: minFloor}
		var sb SysfsBackend
		if useRaw {
			if dev.Max <= minFloor {
				raw = dev.Max
			} else {
				raw = min(max(value, minFloor), dev.Max)
			}
		} else {
			raw = sb.PercentToValueWithExponent(value, tmp, exponential, exponent)
		}
		return raw, m.sysfsPercentForDevice(dev, raw, minFloor, false, exponent)
	}
}

func (m *Manager) updateDevicePreview(deviceID string, value int, useRaw bool, exponential bool, exponent float64) (DeviceClass, int, error) {
	m.stateMutex.Lock()
	defer m.stateMutex.Unlock()

	currentState := m.state
	deviceIndex := -1
	for i, dev := range currentState.Devices {
		if dev.ID == deviceID {
			deviceIndex = i
			break
		}
	}
	if deviceIndex == -1 {
		log.Debugf("Device not found in state: %s", deviceID)
		return "", 0, fmt.Errorf("device not found: %s", deviceID)
	}

	dev := currentState.Devices[deviceIndex]
	minFloor := m.deviceMin(dev)
	raw, linearPercent := m.previewDeviceState(dev, value, useRaw, exponential, exponent)

	newDevices := make([]Device, len(currentState.Devices))
	copy(newDevices, currentState.Devices)
	newDevices[deviceIndex].Min = minFloor
	newDevices[deviceIndex].Current = raw
	newDevices[deviceIndex].CurrentPercent = linearPercent
	m.state = State{Devices: newDevices}

	return dev.Class, raw, nil
}

func (m *Manager) finishDeviceWrite(deviceID string, deviceClass DeviceClass, err error) error {
	if err != nil {
		m.updateState()
		return fmt.Errorf("failed to set brightness: %w", err)
	}
	if deviceClass != ClassDDC {
		log.Debugf("Queueing broadcast for %s", deviceID)
		m.debouncedBroadcast(deviceID)
	}
	return nil
}

func (m *Manager) SetValue(deviceID string, value int) error {
	m.opMutex.Lock()
	defer m.opMutex.Unlock()
	return m.setValueLocked(deviceID, value)
}

func (m *Manager) setValueLocked(deviceID string, value int) error {
	if value < 0 {
		return fmt.Errorf("value out of range: %d", value)
	}

	log.Debugf("SetValue: %s to %d", deviceID, value)

	deviceClass, raw, err := m.updateDevicePreview(deviceID, value, true, false, 1.2)
	if err != nil {
		return err
	}

	switch {
	case deviceClass == ClassDDC:
		if m.ddcBackend == nil {
			err = fmt.Errorf("no DDC backend for %s", deviceID)
			break
		}
		log.Debugf("Calling DDC backend SetValue for %s", deviceID)
		err = m.ddcBackend.SetValue(deviceID, raw, func() {
			m.updateState()
			m.debouncedBroadcast(deviceID)
		})
	case deviceClass == ClassSoftware:
		gamma := m.gamma.Load()
		if gamma == nil {
			err = fmt.Errorf("no gamma control for %s", deviceID)
			break
		}
		err = gamma.SetOutputBrightness(strings.TrimPrefix(deviceID, softwareIDPrefix), raw)
	case m.logindReady && m.logindBackend != nil:
		log.Debugf("Calling logind backend SetValue for %s", deviceID)
		err = m.setRawViaSysfsWithLogind(deviceID, raw)
	case m.nativeBackend != nil:
		log.Debugf("Calling native backend SetValue for %s", deviceID)
		err = m.nativeBackend.SetValue(deviceID, raw)
	default:
		err = fmt.Errorf("no brightness backend for %s", deviceID)
	}

	return m.finishDeviceWrite(deviceID, deviceClass, err)
}

func (m *Manager) SetBrightness(deviceID string, percent int) error {
	return m.SetBrightnessWithMode(deviceID, percent, m.exponential)
}

func (m *Manager) SetBrightnessWithMode(deviceID string, percent int, exponential bool) error {
	return m.SetBrightnessWithExponent(deviceID, percent, exponential, 1.2)
}

func (m *Manager) SetBrightnessWithExponent(deviceID string, percent int, exponential bool, exponent float64) error {
	m.opMutex.Lock()
	defer m.opMutex.Unlock()
	return m.setBrightnessWithExponentLocked(deviceID, percent, exponential, exponent)
}

func (m *Manager) setBrightnessWithExponentLocked(deviceID string, percent int, exponential bool, exponent float64) error {
	if percent < 0 {
		return fmt.Errorf("percent out of range: %d", percent)
	}

	log.Debugf("SetBrightness: %s to %d%%", deviceID, percent)

	deviceClass, raw, err := m.updateDevicePreview(deviceID, percent, false, exponential, exponent)
	if err != nil {
		return err
	}

	switch {
	case deviceClass == ClassDDC:
		if m.ddcBackend == nil {
			err = fmt.Errorf("no DDC backend for %s", deviceID)
			break
		}
		log.Debugf("Calling DDC backend for %s", deviceID)
		err = m.ddcBackend.SetBrightnessWithExponent(deviceID, percent, exponential, exponent, func() {
			m.updateState()
			m.debouncedBroadcast(deviceID)
		})
	case deviceClass == ClassSoftware:
		gamma := m.gamma.Load()
		if gamma == nil {
			err = fmt.Errorf("no gamma control for %s", deviceID)
			break
		}
		err = gamma.SetOutputBrightness(strings.TrimPrefix(deviceID, softwareIDPrefix), raw)
	case m.logindReady && m.logindBackend != nil:
		log.Debugf("Calling logind backend for %s", deviceID)
		err = m.setViaSysfsWithLogindWithExponent(deviceID, percent, exponential, exponent)
	case m.nativeBackend != nil:
		log.Debugf("Calling native backend for %s", deviceID)
		err = m.nativeBackend.SetBrightnessWithExponent(deviceID, percent, exponential, exponent)
	default:
		err = fmt.Errorf("no brightness backend for %s", deviceID)
	}

	return m.finishDeviceWrite(deviceID, deviceClass, err)
}

func (m *Manager) IncrementBrightness(deviceID string, step int) error {
	return m.IncrementBrightnessWithMode(deviceID, step, m.exponential)
}

func (m *Manager) IncrementBrightnessWithMode(deviceID string, step int, exponential bool) error {
	return m.IncrementBrightnessWithExponent(deviceID, step, exponential, 1.2)
}

func (m *Manager) IncrementBrightnessWithExponent(deviceID string, step int, exponential bool, exponent float64) error {
	m.opMutex.Lock()
	defer m.opMutex.Unlock()

	m.stateMutex.RLock()
	currentState := m.state
	var dev Device
	var found bool
	for _, d := range currentState.Devices {
		if d.ID == deviceID {
			dev = d
			found = true
			break
		}
	}
	m.stateMutex.RUnlock()

	if !found {
		return fmt.Errorf("device not found: %s", deviceID)
	}
	if step == 0 {
		return nil
	}

	minFloor := m.deviceMin(dev)
	if dev.Class != ClassSoftware && dev.Max > minFloor && (dev.Max-minFloor) <= 10 {
		delta := -1
		if step > 0 {
			delta = 1
		}
		return m.setValueLocked(deviceID, min(max(dev.Current+delta, minFloor), dev.Max))
	}

	exponent = normalizeExponent(exponent)
	basePercent := dev.CurrentPercent
	if exponential && dev.Class != ClassSoftware && dev.Max > minFloor {
		if dev.Class == ClassDDC {
			basePercent = ddcPercentFromRawWithExponent(dev.Current, dev.Max, true, exponent)
		} else {
			basePercent = m.sysfsPercentForDevice(dev, dev.Current, minFloor, true, exponent)
		}
	}

	newPercent := min(max(basePercent+step, 0), 100)
	targetRaw, _ := m.previewDeviceState(dev, newPercent, false, exponential, exponent)

	if step > 0 && dev.Max > minFloor && targetRaw <= dev.Current && dev.Current < dev.Max {
		return m.setValueLocked(deviceID, dev.Current+1)
	}
	if step < 0 && dev.Max > minFloor && targetRaw >= dev.Current && dev.Current > minFloor {
		return m.setValueLocked(deviceID, dev.Current-1)
	}

	return m.setBrightnessWithExponentLocked(deviceID, newPercent, exponential, exponent)
}

func (m *Manager) DecrementBrightness(deviceID string, step int) error {
	return m.IncrementBrightness(deviceID, -step)
}

func (m *Manager) setRawViaSysfsWithLogind(deviceID string, value int) error {
	parts := strings.SplitN(deviceID, ":", 2)
	if len(parts) != 2 {
		return fmt.Errorf("invalid device id: %s", deviceID)
	}

	subsystem := parts[0]
	name := parts[1]

	dev, err := m.sysfsBackend.GetDevice(deviceID)
	if err != nil {
		return err
	}

	clamped := max(0, min(max(value, dev.minValue), dev.maxBrightness))

	if m.logindBackend == nil {
		return m.sysfsBackend.SetValue(deviceID, clamped)
	}

	if err := m.logindBackend.SetBrightness(subsystem, name, uint32(clamped)); err != nil {
		log.Debugf("logind SetBrightness failed, falling back to direct sysfs: %v", err)
		return m.sysfsBackend.SetValue(deviceID, clamped)
	}

	log.Debugf("set %s to %d/%d via logind", deviceID, clamped, dev.maxBrightness)
	return nil
}

func (m *Manager) setViaSysfsWithLogindWithExponent(deviceID string, percent int, exponential bool, exponent float64) error {
	dev, err := m.sysfsBackend.GetDevice(deviceID)
	if err != nil {
		return err
	}

	value := m.sysfsBackend.PercentToValueWithExponent(percent, dev, exponential, exponent)
	return m.setRawViaSysfsWithLogind(deviceID, value)
}

func (m *Manager) debouncedBroadcast(deviceID string) {
	m.broadcastMutex.Lock()
	defer m.broadcastMutex.Unlock()

	if m.broadcastClosed {
		return
	}

	if m.pendingDeviceIDs == nil {
		m.pendingDeviceIDs = make(map[string]struct{})
	}
	m.pendingDeviceIDs[deviceID] = struct{}{}

	if m.broadcastTimer == nil {
		m.broadcastTimer = time.AfterFunc(150*time.Millisecond, func() {
			m.broadcastMutex.Lock()
			if m.broadcastClosed || len(m.pendingDeviceIDs) == 0 {
				m.broadcastMutex.Unlock()
				return
			}
			ids := make([]string, 0, len(m.pendingDeviceIDs))
			for id := range m.pendingDeviceIDs {
				ids = append(ids, id)
			}
			clear(m.pendingDeviceIDs)
			m.broadcastMutex.Unlock()

			sort.Strings(ids)
			for _, id := range ids {
				m.broadcastDeviceUpdate(id)
			}
		})
	} else {
		m.broadcastTimer.Reset(150 * time.Millisecond)
	}
}

func (m *Manager) broadcastDeviceUpdate(deviceID string) {
	m.stateMutex.RLock()
	var targetDevice *Device
	for _, dev := range m.state.Devices {
		if dev.ID == deviceID {
			devCopy := dev
			targetDevice = &devCopy
			break
		}
	}
	m.stateMutex.RUnlock()

	if targetDevice == nil {
		log.Debugf("Device not found for broadcast: %s", deviceID)
		return
	}

	update := DeviceUpdate{Device: *targetDevice}

	log.Debugf("Broadcasting device update: %s at %d%%", deviceID, targetDevice.CurrentPercent)

	m.updateSubscribers.Publish(update)
}
