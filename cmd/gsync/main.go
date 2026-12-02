// Command gsync syncs a local directory with any git remote.
package main

import (
	"context"
	"errors"
	"fmt"
	"os"

	"github.com/hazembook/gsync/internal/cli"
	"github.com/hazembook/gsync/internal/gsync"
	"github.com/hazembook/gsync/internal/logx"
	"github.com/hazembook/gsync/internal/ui"
)

func main() {
	os.Exit(run(os.Args[1:]))
}

func run(args []string) int {
	cfg, code, err := cli.Parse(args)
	if errors.Is(err, cli.ErrHandled) {
		return code
	}
	if err != nil {
		fmt.Fprintf(os.Stderr, "gsync: error: %v\n", err)
		fmt.Fprintln(os.Stderr, "Run 'gsync --help' for usage.")
		return 2
	}

	logger := logx.New(os.Stderr, cfg.Quiet, cfg.Verbose, cfg.NoColor)
	prompter := ui.New(!cfg.Yes && !cfg.DryRun && ui.CanPrompt())
	app := gsync.New(cfg, logger, prompter)
	return app.Run(context.Background())
}
