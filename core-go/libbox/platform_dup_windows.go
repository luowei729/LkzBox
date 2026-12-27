//go:build windows

package libbox

import "errors"

func dupFD(fd int) (int, error) {
	return -1, errors.New("windows does not use unix tun fd dup")
}
