;; my-distrobox：宿主 shepherd 拉起并守护 distrobox 容器。
;;
;; 为什么需要独立服务：distrobox 只装包，不带开机自启，宿主重启后容器是
;; exited 状态。此前各消费方自己 podman exec，撞上未运行的容器就退 255，
;; 重试若干次后被 shepherd 标记为禁用，整条链断掉——2026-11-09 的 ds-bot
;; 失联就是这么来的（14:08 登录时尝试、连续失败、被禁用，3081 无监听）。
;; 把「拉起容器」抽成服务后，消费方用 #:requirement 声明依赖，容器在不在跑
;; 不再由各消费方自己操心。
;;
;; 四个刻意选择：
;;
;; 1. 常驻进程跑 podman wait，不用 #:one-shot?。one-shot 服务的进程退出会被
;;    shepherd 当作正常收尾（走 stopped 分支，不进 respawn），拉容器失败一次
;;    就再没人重试；而常驻进程让「容器活着」和「服务活着」等价：容器退出 →
;;    podman wait 返回 → 进程退出 → shepherd respawn → 重新拉起并再 wait。
;;    别改成 one-shot，那等于把自愈能力换成一个更短的 start。
;;
;; 2. start 里先用同步的 system* 把容器拉起来，成功后再 forkexec 常驻的
;;    podman wait。同步那一步是给依赖方看的：start 返回时容器必须已经在跑，
;;    否则 ds-bot 会在容器未 running 时抢跑，重新触发同一个故障。代价是
;;    start 阻塞 shepherd 几秒（podman start 对已存在的容器通常 1-3 秒）。
;;
;; 3. 拉容器前先等 /etc/resolv.conf 出现（最多 60 秒），再对 podman start 做
;;    有界重试（5 次、间隔 3 秒）。crun 启动容器时要把该文件 bind 进去，文件
;;    不在就直接 "cannot stat" 退 1；登录时 shepherd 与 tailscaled 同时起步，
;;    早于后者写出该文件就会撞上——2026-11-10 的 00:26 与 15:48 两次哑火都是
;;    这个竞态。消费方 ds-bot 自己虽有同样的等待循环，但容器是在本服务里被
;;    创建的，挡不住。
;;
;;    为什么不用裸 sleep：正常登录时 resolv.conf 早已就绪，条件等待 7 毫秒
;;    就放行，sleep 等于每次登录白等；而 sleep 也覆盖不了 podman 自己的瞬时
;;    失败（pause.pid 回收、storage 锁竞争），所以叠一层有界重试。
;;
;; 4. #:respawn-limit '(3 . 300)：shepherd 默认是 7 秒内重启 5 次就禁用，
;;    而这里每次重启要重走「等待 + podman start」，失败时很容易在窗口内把
;;    次数耗光。改成 5 分钟内最多 3 次，失败后留给人工介入而不是疯狂重试。
;;
;; 容器是 rootless podman 的 my-distrobox（Arch Linux），数据与定义都在容器侧；
;; 本服务只负责起停，不碰容器内的东西。要停容器：先 herd stop my-distrobox
;; （停掉守护进程）再 podman stop，否则 wait 返回后会立刻被 respawn 拉回来。

(use-modules (shepherd service))

(define podman "/run/current-system/profile/bin/podman")
(define container "my-distrobox")

;; 拉起容器
;; 等 DNS 配置就绪并把容器拉到 running；返回 #t 由 system* 的成功退出体现
(define pull-container
  (string-append
   "i=0; while [ ! -f /etc/resolv.conf ] && [ $i -lt 60 ]; do i=$((i+1)); sleep 1; done; "
   "n=0; until " podman " start " container
   "; do n=$((n+1)); if [ $n -ge 5 ]; then exit 1; fi; sleep 3; done"))

(register-services
 (list (service '(my-distrobox)
                #:start (lambda args
                          (and (zero? (system* "/bin/sh" "-c" pull-container))
                               ((make-forkexec-constructor
                                 (list podman "wait" container)
                                 #:log-file
                                 "/home/brokenshine/.local/state/shepherd/my-distrobox.log")
                                args)))
                #:stop (make-kill-destructor)
                #:respawn? #t
                #:respawn-limit '(3 . 300))))
