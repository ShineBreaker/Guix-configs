;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT

(use-modules (gnu home services shepherd)
             (gnu services)
             (gnu packages admin)
             (gnu packages guile)
             (gnu services shepherd)
             (srfi srfi-13)
             (guix gexp))

;; 延迟求值构造器
;; 把 CONSTRUCTOR 推迟到服务 start 时调用，服务因此读到 Shepherd 当前的进程环境；依赖图形会话的服务必须用它。
(define (session-start constructor)
  #~(lambda args
      (#$constructor args)))

;; 图形会话依赖判断
;; 沿 Shepherd requirement 链识别需要图形会话的服务，供交接动作批量启动。
(define requires-graphical-session?
  #~(lambda (service)
      (let loop ([pending (service-requirement service)] [seen '()])
        (if (null? pending)
            #f
            (let ([name (car pending)] [rest (cdr pending)])
              (cond [(memq name '(graphical-session wayland-display x11-display)) #t]
                    [(memq name seen) (loop rest seen)]
                    [else (loop (append rest
                                        (if (lookup-service name)
                                            (service-requirement (lookup-service name))
                                            '()))
                                (cons name seen))]))))))

;; 图形会话手动服务
;; 这些服务保持启用但不随环境交接自动启动，仍由 herd start 显式拉起。
(define %graphical-session-manual '(kdeconnect))

;; 图形会话闸门启动
;; 没有交接环境就同步抛错，服务停在失败态；有交接环境则拉起监视进程。
(define graphical-session-start
  #~(lambda args
      (let ([wayland-display (getenv "WAYLAND_DISPLAY")])
        (unless (and wayland-display (not (string=? wayland-display "")))
          (error "graphical-session：未收到合成器交接的环境")))
      (let ([socket (getenv "WAYLAND_DISPLAY")])
        ((make-forkexec-constructor
          (list #$(file-append guile-3.0 "/bin/guile")
                "--no-auto-compile"
                #$(local-file "../../files/scripts/graphical-session-watch")
                (if (string-prefix? "/" socket)
                    socket
                    (string-append
                     (or (getenv "XDG_RUNTIME_DIR")
                         (format #f "/run/user/~a" (getuid)))
                     "/" socket))
                #$(file-append shepherd-for-home "/bin/herd"))
          #:log-file
          "/home/brokenshine/.local/state/shepherd/graphical-session.log")
         args))))

;; 图形会话闸门停止
;; 清掉运行期会话变量并终止监视进程，下一次交接前 start 不带旧值通过。
(define graphical-session-stop
  #~(lambda args
      (for-each unsetenv
                '("WAYLAND_DISPLAY" "DISPLAY" "NIRI_SOCKET"
                  "XDG_CURRENT_DESKTOP" "XDG_SESSION_TYPE"
                  "DBUS_SESSION_BUS_ADDRESS"))
      (apply (make-kill-destructor) args)))

;; 图形会话交接动作
;; 写入合成器交接的 VAR=VAL 并启动闸门及图形依赖服务。
(define graphical-session-set-environment
  (shepherd-action
   (name 'set-environment)
   (procedure
    #~(lambda (_ . args)
        (for-each putenv args)
        (and=> (lookup-service 'graphical-session)
               (lambda (service)
                 (start-service service)))
        (let ([services-to-start '()])
          (for-each-service
           (lambda (service)
             (when (and (not (memq (service-canonical-name service)
                                   '#$%graphical-session-manual))
                        (#$requires-graphical-session? service)
                        (service-enabled? service)
                        (not (service-running? service)))
               (set! services-to-start
                     (cons (service-canonical-name service)
                           services-to-start)))))
          (start-in-the-background services-to-start))))
   (documentation
    "Set environment variables in Shepherd and start enabled graphical-session dependents.")))

;; 图形会话闸门
;; graphical-session 只有在收到合成器交接的环境后才能启动，由监视进程持有，合成器退出即停止；wayland-display 与 x11-display 是它的别名。
(define %home-session-services
  (list (simple-service 'graphical-session home-shepherd-service-type
                        (list (shepherd-service
                               (provision '(graphical-session))
                               (documentation
                                "图形会话闸门：收到合成器交接的环境后才就绪，合成器退出即停止。")
                               (respawn? #f)
                               (start graphical-session-start)
                               (stop graphical-session-stop)
                               (actions (list graphical-session-set-environment)))
                              (shepherd-service
                               (provision '(wayland-display))
                               (requirement '(graphical-session))
                               (documentation "Wayland 显示就绪，等同图形会话闸门。")
                               (respawn? #f)
                               (start #~(const #t))
                               (stop #~(const #f)))
                              (shepherd-service
                               (provision '(x11-display))
                               (requirement '(graphical-session))
                               (documentation "X11 显示就绪，等同图形会话闸门。")
                               (respawn? #f)
                               (start #~(const #t))
                               (stop #~(const #f)))))))
