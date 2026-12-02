// Package logx provides gsync's leveled stderr logger.
package logx

import (
	"fmt"
	"io"
	"os"
)

type level int

const (
	levelDebug level = iota
	levelInfo
	levelOK
	levelWarn
	levelError
)

var levelNames = map[level]string{
	levelDebug: "DEBUG",
	levelInfo:  "INFO",
	levelOK:    "OK",
	levelWarn:  "WARN",
	levelError: "ERROR",
}

var levelColors = map[level]string{
	levelDebug: "\x1b[90m", // bright black
	levelInfo:  "\x1b[34m", // blue
	levelOK:    "\x1b[32m", // green
	levelWarn:  "\x1b[33m", // yellow
	levelError: "\x1b[31m", // red
}

// Logger writes gsync's log lines to a single writer (stderr by convention).
type Logger struct {
	Out     io.Writer
	Quiet   bool
	Verbose bool
	Color   bool
}

// New builds a logger. Color is enabled only when out is a terminal and the
// caller has not disabled it.
func New(out io.Writer, quiet, verbose, noColor bool) *Logger {
	return &Logger{
		Out:     out,
		Quiet:   quiet,
		Verbose: verbose,
		Color:   !noColor && isTerminal(out),
	}
}

func isTerminal(w io.Writer) bool {
	f, ok := w.(*os.File)
	if !ok {
		return false
	}
	fi, err := f.Stat()
	if err != nil {
		return false
	}
	return fi.Mode()&os.ModeCharDevice != 0
}

func (l *Logger) log(lv level, format string, args ...any) {
	if lv != levelError && l.Quiet {
		return
	}
	if lv == levelDebug && !l.Verbose {
		return
	}
	label := levelNames[lv]
	if l.Color {
		label = levelColors[lv] + label + "\x1b[0m"
	}
	_, _ = fmt.Fprintf(l.Out, "[gsync] %s: %s\n", label, fmt.Sprintf(format, args...))
}

func (l *Logger) Debugf(format string, args ...any) { l.log(levelDebug, format, args...) }
func (l *Logger) Infof(format string, args ...any)  { l.log(levelInfo, format, args...) }
func (l *Logger) OKf(format string, args ...any)    { l.log(levelOK, format, args...) }
func (l *Logger) Warnf(format string, args ...any)  { l.log(levelWarn, format, args...) }
func (l *Logger) Errorf(format string, args ...any) { l.log(levelError, format, args...) }
