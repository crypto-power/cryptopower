//go:build !linux

package evm

import "os"

func publishNew(src, dst string) error { return os.Link(src, dst) }
