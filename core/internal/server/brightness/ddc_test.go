package brightness

import (
	"testing"
)

func TestDDCBackend_PercentConversions(t *testing.T) {
	tests := []struct {
		name      string
		max       int
		percent   int
		wantValue int
	}{
		{
			name:      "0% should map to minValue=1",
			max:       100,
			percent:   0,
			wantValue: 1,
		},
		{
			name:      "50% should be ~50",
			max:       100,
			percent:   50,
			wantValue: 50,
		},
		{
			name:      "100% should be max",
			max:       100,
			percent:   100,
			wantValue: 100,
		},
		{
			name:      "50% with max=50 should be 25",
			max:       50,
			percent:   50,
			wantValue: 25,
		},
		{
			name:      "100% with max=50 should be 50",
			max:       50,
			percent:   100,
			wantValue: 50,
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got := ddcRawFromPercent(tt.percent, tt.max)
			diff := got - tt.wantValue
			if diff < 0 {
				diff = -diff
			}
			if diff > 1 {
				t.Errorf("ddcRawFromPercent() = %v, want %v (±1)", got, tt.wantValue)
			}
		})
	}
}

func TestDDCBackend_PercentConversionsExponential(t *testing.T) {
	if got := ddcRawFromPercentWithExponent(0, 50, true, 2.0); got != 1 {
		t.Errorf("exp 0%% = %d, want 1", got)
	}
	if got := ddcRawFromPercentWithExponent(50, 100, true, 2.0); got != 25 {
		t.Errorf("exp 50%% = %d, want 25", got)
	}
	if got := ddcRawFromPercentWithExponent(100, 50, true, 2.0); got != 50 {
		t.Errorf("exp 100%% = %d, want 50", got)
	}
	if got := ddcRawFromPercentWithExponent(50, 100, true, 0); got != ddcRawFromPercentWithExponent(50, 100, true, 1.2) {
		t.Errorf("zero exponent did not normalize to 1.2")
	}
}

func TestDDCBackend_ValueToPercent(t *testing.T) {
	tests := []struct {
		name        string
		max         int
		value       int
		wantPercent int
		tolerance   int
	}{
		{
			name:        "min value should be 1%",
			max:         100,
			value:       1,
			wantPercent: 1,
			tolerance:   0,
		},
		{
			name:        "mid value should be ~50%",
			max:         100,
			value:       50,
			wantPercent: 50,
			tolerance:   2,
		},
		{
			name:        "max value should be 100%",
			max:         100,
			value:       100,
			wantPercent: 100,
			tolerance:   0,
		},
		{
			name:        "mid value with max=50 should be 50%",
			max:         50,
			value:       25,
			wantPercent: 50,
			tolerance:   0,
		},
		{
			name:        "zero raw should be 0%",
			max:         50,
			value:       0,
			wantPercent: 0,
			tolerance:   0,
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got := ddcPercentFromRaw(tt.value, tt.max)
			diff := got - tt.wantPercent
			if diff < 0 {
				diff = -diff
			}
			if diff > tt.tolerance {
				t.Errorf("ddcPercentFromRaw() = %v, want %v (±%d)", got, tt.wantPercent, tt.tolerance)
			}
		})
	}
}

func TestDDCBackend_PercentFromRawWithExponentRoundTrip(t *testing.T) {
	if got := ddcPercentFromRawWithExponent(0, 100, true, 2.0); got != 0 {
		t.Errorf("exp raw 0 = %d, want 0", got)
	}
	if got := ddcPercentFromRawWithExponent(1, 100, true, 2.0); got != 1 {
		t.Errorf("exp raw 1 = %d, want 1", got)
	}
	if got := ddcPercentFromRawWithExponent(1, 1, true, 2.0); got != 1 {
		t.Errorf("exp max=1 raw=1 = %d, want 1", got)
	}
	if got := ddcPercentFromRawWithExponent(120, 100, true, 2.0); got != 100 {
		t.Errorf("exp clamped raw > max = %d, want 100", got)
	}
	if got := ddcPercentFromRawWithExponent(25, 50, false, 2.0); got != ddcPercentFromRaw(25, 50) {
		t.Errorf("non-exp = %d, want %d", got, ddcPercentFromRaw(25, 50))
	}

	for _, maxVal := range []int{50, 100, 200} {
		for _, exp := range []float64{0, 1.2, 2.0, 3.0} {
			for pct := 1; pct <= 100; pct++ {
				raw := ddcRawFromPercentWithExponent(pct, maxVal, true, exp)
				gotPct := ddcPercentFromRawWithExponent(raw, maxVal, true, exp)
				reRaw := ddcRawFromPercentWithExponent(gotPct, maxVal, true, exp)
				if reRaw != raw {
					t.Errorf("round-trip max=%d exp=%.1f pct=%d: raw=%d -> pct=%d -> raw=%d", maxVal, exp, pct, raw, gotPct, reRaw)
				}
			}
		}
	}
}
