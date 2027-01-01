package cmd

import (
	"slices"
	"testing"
)

func TestAllProbes(t *testing.T) {
	for _, tc := range []struct {
		args []string
		want []string
	}{
		{nil, []string{"bor", "heimdall", "spans", "milestones", "checkpoints"}},
		// The form the monitor action uses.
		{[]string{"--skip-spans=false", "--skip-milestones=true", "--skip-checkpoints=true"}, []string{"bor", "heimdall", "spans"}},
	} {
		c := allCmd()
		if err := c.ParseFlags(tc.args); err != nil {
			t.Fatal(err)
		}
		var got []string
		for _, p := range allProbes(c) {
			got = append(got, p.Name())
		}
		if !slices.Equal(got, tc.want) {
			t.Errorf("%v: got %v, want %v", tc.args, got, tc.want)
		}
	}
}
