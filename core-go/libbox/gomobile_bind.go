package libbox

// 显式引入 gomobile/bind，确保 go.mod 包含该包，
// 避免 CI 执行 gomobile bind 时报 "github.com/sagernet/gomobile/bind is not found"。
import (
	_ "github.com/sagernet/gomobile/bind"
	_ "github.com/sagernet/gomobile/bind/java"
)
