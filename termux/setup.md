# 用 Termux 把旧手机变成一台小 Linux 服务器

前提：已完成 `opkit.ps1 server -On -Execute`，并且清单 `server` 里该关的自动更新都关掉了。

## 1. 装 Termux（别从 Google Play 装）

Play 商店那一版从 2020 年起就不再更新，`pkg install` 会直接失败。**只从 F-Droid 装**：

- F-Droid 站内搜 `Termux`，装 `Termux` 本体即可
- 需要更全的工具时再装 `Termux:API`（这是独立 App，不是插件）

## 2. 基础配置

```bash
pkg update && pkg upgrade -y
pkg install -y openssh nano htop
```

## 3. 起 SSH（局域网里用电脑连手机）

```bash
passwd                 # 先给自己设一个密码，不设连不上
whoami                 # 记住这里的用户名，一般是 u0_a123 这种
sshd                   # 默认监听 8022，不是 22
ip a | grep 'inet '     # 找 wlan0 那一行的 IP
```

电脑上连：

```bash
ssh -p 8022 u0_a123@192.168.1.50
```

## 4. 防休眠（关键一步）

```bash
termux-wake-lock       # 拿一个 wake lock，通知栏会出现常驻通知
```

这一步不做，锁屏几分钟后 SSH 就断。`server -On` 解决的是"系统层面别睡"，`termux-wake-lock` 解决的是"Termux 这个进程别被回收"，两件事都要做。

## 5. 常用几件事

**当文件服务器（在电脑浏览器里访问手机文件）**

```bash
cd ~/storage/shared    # 先执行一次 termux-setup-storage 授权
pkg install -y python
python -m http.server 8080
```

**当下载机**

```bash
pkg install -y aria2
aria2c --dir=/sdcard/Download "https://example.com/big.iso"
```

**当定时任务机**

```bash
pkg install -y cronie
crond                  # 然后 crontab -e 写任务
```

## 6. 从外网访问（可选）

两条路，按需求选：

- **Tailscale**：手机装 Tailscale App 登录同一账号，电脑上直接用 100.x 的地址连，不需要公网 IP 也不用改路由器。
- **SSH 反向隧道**：有一台公网 VPS 时，手机端执行 `ssh -R 8022:localhost:8022 user@your-vps`，然后在 VPS 上 `ssh -p 8022 localhost`。缺点是要自己维持长连接。

## 7. 已知坑

- **Android 12+ 的 phantom process killer**：系统会杀掉后台子进程（超过 32 个就动手），表现是 `node`、`python` 之类跑一会儿就没了。可以用 adb 放宽：`adb shell device_config put activity_manager max_phantom_processes 2147483647`。**这条在 Android 12+ 才有效，本仓库的测试机是 Android 7，未实测。**
- **长期插电**：锂电池常年 100% 挂着会鼓包。MIUI 有「充电保护（限充 80%）」，其他 ROM 可以在智能插座上做定时通断，比一直插着安全。
- **OTA 升级**：部分被 `--user 0` 卸载的包在系统升级后会回来，升级完重跑一次 `apply` 即可。