;; my-distrobox：宿主 shepherd 拉起 distrobox 容器。
;;
;; 为什么需要独立服务：distrobox 只装包，不带开机自启，宿主重启后容器是
;; exited 状态。此前各消费方自己 podman exec，撞上未运行的容器就退 255，
;; 重试若干次后被 shepherd 标记为禁用，整条链断掉——2026-11-09 的 ds-bot
;; 失联就是这么来的（14:08 登录时尝试、连续失败、被禁用，3081 无监听）。
;; 把「拉起容器」抽成服务后，消费方用 #:requirement 声明依赖，容器在不在跑
;; 不再由各消费方自己操心。
;;
;; 三个刻意选择：
;;
;; 1. #:one-shot? #t —— 容器起来即达成目标，没有需要守护的常驻进程。one-shot
;;    服务每次被依赖触发时都会重新执行 start，而 podman start 幂等，所以容器
;;    被外部停掉后再启动依赖方，容器会被重新拉起；普通服务会把「已启动」缓存
;;    成不再检查的旧状态，容器被外部停掉后就再也拉不起来。
;;    代价：one-shot 服务启动后即标记为 stopped，shepherd 不会对它调 stop，
;;    所以没有 #:stop 方法。要单独停容器用 podman stop my-distrobox。
;;
;; 2. start 用同步的 system*，不用 make-system-constructor —— 后者内部是
;;    spawn-shell-command（异步），start 返回时 podman 还没跑完，依赖方会在
;;    容器未 running 时抢跑，重新触发同一个故障。system* 会阻塞 shepherd 的
;;    调度几秒（podman start 对已存在的容器通常 1-3 秒），这是换取依赖顺序
;;    正确的代价。
;;
;; 3. start 前先等 /etc/resolv.conf 出现（最多 60 秒），再对 podman start 做有界
;;    重试（5 次、间隔 3 秒）。crun 启动容器时要把该文件 bind 进去，文件不在就直
;;    接 "cannot stat" 退 1；登录时 shepherd 与 tailscaled 同时起步，早于后者写出
;;    该文件就会撞上——2026-11-10 的 00:26 与 15:48 两次哑火都是这个竞态。消费方
;;    ds-bot 自己虽有同样的等待循环，但容器是在本服务 start 里被创建的，挡不住。
;;
;;    为什么不用裸 sleep：正常登录时 resolv.conf 早已就绪，条件等待 7 毫秒就放行，
;;    sleep 等于每次登录白等；而 sleep 也覆盖不了 podman 自己的瞬时失败（pause.pid
;;    回收、storage 锁竞争），所以叠一层有界重试。重试用尽仍失败才返回非零，此时
;;    shepherd 会把 adhoc-services 判失败并禁用，需要人工 herd enable——这是本层
;;    兜不住的边界。
;;
;; 容器是 rootless podman 的 my-distrobox（Arch Linux），数据与定义都在容器侧；
;; 本服务只负责起停，不碰容器内的东西。

(use-modules (shepherd service))

(define podman "/run/current-system/profile/bin/podman")
(define container "my-distrobox")

(register-services
 (list (service '(my-distrobox)
                #:start (lambda args
                          (zero? (system* "/bin/sh" "-c"
                                          (string-append
                                           "i=0; while [ ! -f /etc/resolv.conf ] && [ $i -lt 60 ]; do i=$((i+1)); sleep 1; done; "
                                           "n=0; until " podman " start " container
                                           "; do n=$((n+1)); if [ $n -ge 5 ]; then exit 1; fi; sleep 3; done"))))
                #:one-shot? #t)))
