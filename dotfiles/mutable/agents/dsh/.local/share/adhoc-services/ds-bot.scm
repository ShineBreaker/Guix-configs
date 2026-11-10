;; ds-bot：宿主 shepherd 拉起，经 distrobox 进 my-distrobox 跑 DS Bot 的 AppImage。
;; 独立 DSH host。adhoc-services 按文件名加载，服务名须与文件名一致。
;;
;; 部署方式（2026-11-09 用户拍板：AppImage 直接在容器里跑最简单）：
;;   - 应用：~/.local/share/ds-bot/ 下最新的 DS-Bot-*-linux-x86_64.AppImage。
;;     不写死版本号：AppImage 自带更新器，下载完新版会就地替换原文件
;;     （0.3.1 被换成 0.3.2，2026-11-10 实录），写死版本名会让服务在下次
;;     自更新后找不到文件、无限重试。用 ls -t 取最新，零维护。
;;     （Electron 壳 + 内置 node，壳负责 spawn host.mjs）
;;   - 数据：AppImage 默认 ~/.local/share/ds-bot/data（会话/记忆/IM/定时任务都在里面）
;;   - 工作空间：AppImage 默认 ~/Documents/DS-Bot
;;   - 身份：容器 uid 1000（brokenshine）= 宿主会话用户——容器内外同一个用户；
;;     root 只做装包这类 provisioning
;;   - 端口 3081：容器是 host 网络模式，容器内 127.0.0.1:3081 即宿主同一地址；
;;     主系统 DSH web 占 3080，两者并存互不干扰
;;
;; 为什么用 podman exec -u 1000 而不是 distrobox enter：podman exec 给的是干净环境
;; （镜像 ENV + -e 覆盖），AppRun 的探测逻辑（unshare -Ur、自动追加 --no-sandbox）
;; 在干净环境里行为可预期。从交互 shell 继承环境会把当前实例的
;; APPIMAGE/APPDIR/DSH_*/DS_BOT_* 带进来，AppRun 会走错分支——
;; 实测报 "dsbot: bad option: --no-sandbox"（2026-11-09 排了半小时）。
;; 在容器里手起 AppImage 时用 env -i 清场同理。
;;
;; 显示：Electron 壳需要一个 X（网页 GUI 走 3081，窗口本身不需要人看）。
;; :99 与 Wayland 桌面栈共用（那边启动时也先检查再起），没有就现起一个 Xvfb。
;;
;; 进容器后先按端口清掉上一次的实例再起新的。shepherd 的 make-kill-destructor
;; 只杀它记录的子进程（宿主侧那条 sh），容器内的应用是孙子进程，杀不到——于是
;; herd restart 会留下旧实例占着 3081，新实例 webserver EADDRINUSE 起不来，连锁让
;; llm 等服务 inactive，ds-bot 整体进入只读（2026-11-08 实录）。
;; 用 fuser -k 按端口杀，不用 pkill -f：本进程自己的命令行里就含着 AppImage 路径，
;; pkill 的模式会匹配到自己，直接把承载它的 sh 杀掉，shepherd 记到退出码 143。
;;
;; 环境变量在容器内显式 export，不依赖继承：
;;    - HOME 指到 /home/brokenshine，AppRun 据此把 DS_BOT_HOME 定到
;;      ~/.local/share/ds-bot/data、DS_BOT_WORKSPACE 定到 ~/Documents/DS-Bot
;;    - node 用 AppImage 内置的 primary-runtime/dependencies/node/bin/node，
;;      不跟随容器系统 node 的版本演进
;;    - DS_BOT_USER_DSH_HOME 指到 ~/.dsh，让 host 不去找用户自己的 DSH
;;      团队做首次运行导入
;;
;; 日志写 ~/.local/state/dsh/ds-bot.log；DSH 自己另有一份
;; ~/.local/share/ds-bot/data/logs/，两者不冲突。

(use-modules (shepherd service))

(register-services
 (list (service '(ds-bot)
                ;; start 必须包一层 lambda：直接给 make-forkexec-constructor
                ;; 的求值结果会把环境固化在加载时刻（见 config.org 服务构造函数段）。
                #:start (lambda args
                          ((make-forkexec-constructor
                            (list "/bin/sh" "-c"
                                  "i=0; while [ ! -f /etc/resolv.conf ] && [ $i -lt 60 ]; do i=$((i+1)); sleep 1; done; exec /run/current-system/profile/bin/podman exec -u 1000 -e HOME=/home/brokenshine -e DISPLAY=:99 -e LANG=zh_CN.UTF-8 my-distrobox /bin/sh -lc 'export HOME=/home/brokenshine; export DISPLAY=:99; export LANG=zh_CN.UTF-8; xdpyinfo >/dev/null 2>&1 || { Xvfb :99 -screen 0 1440x900x24 >/tmp/dsbot-xvfb.log 2>&1 & sleep 1; }; pkill -x dsbot 2>/dev/null; command -v fuser >/dev/null 2>&1 && fuser -k 3081/tcp 2>/dev/null; sleep 1; app=$(ls -t /home/brokenshine/.local/share/ds-bot/DS-Bot-*-linux-x86_64.AppImage 2>/dev/null | head -1); [ -n \"$app\" ] || { echo \"ds-bot: ~/.local/share/ds-bot/ 下没有 DS-Bot AppImage\"; exit 1; }; exec \"$app\" --no-sandbox'")
                            #:log-file
                            "/home/brokenshine/.local/state/dsh/ds-bot.log")
                           args))
                #:stop (make-kill-destructor)
                #:requirement '(my-distrobox)
                #:respawn? #t
                ;; DS Bot 崩掉通常是 Electron 启动即退，两次之间只有几百毫秒；
                ;; shepherd 默认「7 秒内 5 次」的窗口会瞬间用光重启额度并禁用。
                ;; 放宽到 1 小时内 5 次：单次崩溃能自愈，排障时密集重启也不至于
                ;; 几分钟就把额度耗光（2026-11-10 调试时正是这样被停摆的）。
                #:respawn-limit '(5 . 3600))))
