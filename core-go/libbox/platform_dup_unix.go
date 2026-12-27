//go:build !windows

package libbox

import "syscall"

func dupFD(fd int) (int, error) {
	return syscall.Dup(fd)
}
