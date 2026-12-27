package main

import (
	"flag"
	"fmt"
	"os"
	"os/signal"
	"sync"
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

	case "batch-urltest":
		// 单核流式批量测速：只启动 1 个 sing-box 核心实例并发测试所有节点，
		// 每完成一个节点立刻向 stdout 输出一行 "tag=ms"，供桌面端 Flutter 实时逐条刷新 UI。
		fs := flag.NewFlagSet("batch-urltest", flag.ExitOnError)
		cfgPath := fs.String("c", "", "包含全部待测 outbounds 的 sing-box JSON 配置文件路径")
		tagsCSV := fs.String("tags", "", "逗号分隔的待测 outbound tag 列表")
		testURL := fs.String("url", "http://www.gstatic.com/generate_204", "测速目标 URL")
		timeoutMs := fs.Int("timeout", 6000, "单节点超时毫秒数")
		concurrency := fs.Int("concurrency", 6, "并发测速协程数")
		_ = fs.Parse(os.Args[2:])
		if *cfgPath == "" || *tagsCSV == "" {
			fmt.Fprintln(os.Stderr, "错误：必须通过 -c 与 -tags 指定配置与待测节点列表")
			os.Exit(2)
		}
		raw, err := os.ReadFile(*cfgPath)
		if err != nil {
			fmt.Fprintf(os.Stderr, "读取配置失败: %v\n", err)
			os.Exit(1)
		}
		cb := &stdoutBatchCallback{}
		err = libbox.BatchUrlTestWithCallback(string(raw), *tagsCSV, *testURL, *timeoutMs, *concurrency, cb)
		if err != nil {
			fmt.Fprintf(os.Stderr, "批量测速失败: %v\n", err)
			os.Exit(1)
		}
		return

	default:
		printUsage()
		os.Exit(2)
	}
}

type stdoutBatchCallback struct {
	mu sync.Mutex
}

func (c *stdoutBatchCallback) OnResult(tag string, ms int) {
	c.mu.Lock()
	fmt.Printf("%s=%d\n", tag, ms)
	c.mu.Unlock()
}

func printUsage() {
	fmt.Fprintln(os.Stderr, "用法: lkzbox-core <version|check -c config.json|run -c config.json|urltest -c config.json>")
}
