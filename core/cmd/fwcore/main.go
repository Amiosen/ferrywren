// fwcore is the helper the app calls: "parse" or "config", JSON on stdout.
package main

import (
	"encoding/json"
	"fmt"
	"io"
	"os"

	"ferrywren/core/config"
	"ferrywren/core/sub"
)

func main() {
	if err := run(); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func run() error {
	input, err := io.ReadAll(os.Stdin)
	if err != nil {
		return err
	}
	var out any
	switch {
	case len(os.Args) == 2 && os.Args[1] == "parse":
		nodes, skipped := sub.Parse(string(input))
		out = map[string]any{"nodes": append([]sub.Node{}, nodes...), "skipped": skipped}
	case len(os.Args) == 2 && os.Args[1] == "config":
		var r config.Request
		if err := json.Unmarshal(input, &r); err != nil {
			return err
		}
		if out, err = config.Build(r); err != nil {
			return err
		}
	default:
		return fmt.Errorf("usage: fwcore parse|config")
	}
	return json.NewEncoder(os.Stdout).Encode(out)
}
