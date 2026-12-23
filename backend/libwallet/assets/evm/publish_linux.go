//go:build linux

package evm

import "golang.org/x/sys/unix"

// Android forbids hard links in app storage. Publish the synced temporary
// file atomically without replacing a concurrent creator's account.
func publishNew(src, dst string) error {
	return unix.Renameat2(unix.AT_FDCWD, src, unix.AT_FDCWD, dst, unix.RENAME_NOREPLACE)
}
