package main

import (
	"flag"
	"fmt"
	"os"
	"os/signal"
	"syscall"

	"github.com/luowei729/lkzbox-core/libbox"
)

// lkzbox-core 是桌面端（Windows / macOS / Linux）统一内嵌的 FlowTLS sing-box 核心进程。
// Flutter 桌面端通过子进程或提权守护服务拉起本程序，并通过 Clash API (HTTP/WebSocket)
// 获取实时流量、连接列表与日志，实现 UI 与内核进程隔离，崩溃互不影响。
func main() {
	if len(os.Args) < 2 {
		printUsage()
		os.Exit(2)
	}

	cmd := os.Args[1]
	switch cmd {
	case "version", "-v", "--version":
		fmt.Printf("lkzbox-core %s (flowtls + hysteria v1/v2)\n", libbox.CoreVersion())
		return

	case "check":
		fs := flag.NewFlagSet("check", flag.ExitOnError)
		cfgPath := fs.String("c", "", "sing-box JSON 配置文件路径")
		_ = fs.Parse(os.Args[2:])
		if *cfgPath == "" {
			fmt.Fprintln(os.Stderr, "错误：必须通过 -c 指定配置文件路径")
			os.Exit(2)
		}
		raw, err := os.ReadFile(*cfgPath)
		if err != nil {
			fmt.Fprintf(os.Stderr, "读取配置失败: %v\n", err)
			os.Exit(1)
		}
		if err := libbox.CheckConfig(string(raw)); err != nil {
			fmt.Fprintf(os.Stderr, "配置校验失败: %v\n", err)
			os.Exit(1)
		}
		fmt.Println("ok")
		return

	case "run":
		fs := flag.NewFlagSet("run", flag.ExitOnError)
		cfgPath := fs.String("c", "", "sing-box JSON 配置文件路径")
		_ = fs.Parse(os.Args[2:])
		if *cfgPath == "" {
			fmt.Fprintln(os.Stderr, "错误：必须通过 -c 指定配置文件路径")
			os.Exit(2)
		}
		raw, err := os.ReadFile(*cfgPath)
		if err != nil {
			fmt.Fprintf(os.Stderr, "读取配置失败: %v\n", err)
			os.Exit(1)
		}

		svc := libbox.NewService()
		if err := svc.Start(string(raw)); err != nil {
			fmt.Fprintf(os.Stderr, "启动核心失败: %v\n", err)
			os.Exit(1)
		}
		fmt.Printf("lkzbox-core %s started\n", libbox.CoreVersion())

		// 监听系统终止信号，确保退出时完整关闭 TUN 与套接字，避免残留路由规则。
		sigCh := make(chan os.Signal, 2)
		signal.Notify(sigCh, syscall.SIGINT, syscall.SIGTERM)
		<-sigCh
		_ = svc.Stop()
		return

	case "urltest":
		fs := flag.NewFlagSet("urltest", flag.ExitOnError)
		cfgPath := fs.String("c", "", "sing-box JSON 配置文件路径")
		tag := fs.String("tag", "proxy", "出站 tag")
		testURL := fs.String("url", "http://www.gstatic.com/generate_204", "测速目标 URL")
		timeoutMs := fs.Int("timeout", 5000, "超时毫秒数")
		_ = fs.Parse(os.Args[2:])
		if *cfgPath == "" {
			fmt.Fprintln(os.Stderr, "错误：必须通过 -c 指定配置文件路径")
			os.Exit(2)
		}
		raw, err := os.ReadFile(*cfgPath)
		if err != nil {
			fmt.Fprintf(os.Stderr, "读取配置失败: %v\n", err)
			os.Exit(1)
		}
		ms, err := libbox.UrlTest(string(raw), *tag, *testURL, *timeoutMs)
		if err != nil {
			fmt.Fprintf(os.Stderr, "测速失败: %v\n", err)
			os.Exit(1)
		}
		fmt.Printf("%d\n", ms)
		return

	default:
		printUsage()
		os.Exit(2)
	}
}

func printUsage() {
	fmt.Fprintln(os.Stderr, "用法: lkzbox-core <version|check -c config.json|run -c config.json|urltest -c config.json>")
}
