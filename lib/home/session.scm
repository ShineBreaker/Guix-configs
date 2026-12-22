;; -*- mode: scheme; -*-
;; SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
;;
;; SPDX-License-Identifier: MIT

(use-modules (gnu home services shepherd)
             (gnu services)
             (gnu packages admin)
             (gnu packages guile)
             (gnu services shepherd)
             (guix gexp))

;; 延迟求值构造器
;; 把 CONSTRUCTOR 推迟到服务 start 时调用，服务因此读到 Shepherd 当前的进程环境；依赖图形会话的服务必须用它。
(define (session-start constructor)
  #~(lambda args
      (#$constructor args)))

;; 依赖判断
;; REQUIREMENT 链能走到 graphical-session、wayland-display 或 x11-display 的服务才由交接动作启动。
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

;; 静默启动
;; 拉起 SERVICE 并吞掉异常：单个服务失败不影响交接动作其余步骤。
(define start-service-quietly
  #~(lambda (service)
      (catch #t (lambda () (start-service service)) (const #f))))

;; 图形会话手动服务
;; auto-start? 为 #f 的图形会话服务（lib/home/desktop.scm 的 kdeconnect）交接时不自动拉起，仍由 herd start 手动启动。
(define %graphical-session-manual '(kdeconnect))

;; 图形会话闸门启动
;; 没有交接环境就同步抛错，服务停在失败态；有交接环境则拉起监视进程。
(define graphical-session-start
  #~(lambda args
      (unless (getenv "WAYLAND_DISPLAY")
        (error "graphical-session：未收到合成器交接的环境"))
      ((make-forkexec-constructor
        (list #$(file-append guile-3.0 "/bin/guile")
              "--no-auto-compile"
              #$(local-file "../../files/scripts/graphical-session-watch")
              (string-append
               (or (getenv "XDG_RUNTIME_DIR")
                   (format #f "/run/user/~a" (getuid)))
               "/"
               (getenv "WAYLAND_DISPLAY"))
              #$(file-append shepherd-for-home "/bin/herd"))
        #:log-file
        "/home/brokenshine/.local/state/shepherd/graphical-session.log")
       args)))

;; 图形会话闸门停止
;; 清掉运行期会话变量并终止监视进程，下一次交接前 start 不带旧值通过。
(define graphical-session-stop
  #~(lambda args
      (for-each unsetenv
                '("WAYLAND_DISPLAY" "DISPLAY" "NIRI_SOCKET"
                  "XDG_CURRENT_DESKTOP" "XDG_SESSION_TYPE"))
      (apply (make-kill-destructor) args)))

;; 图形会话交接动作
;; 写入合成器交接的 VAR=VAL，启动闸门与依赖它的已启用服务，跳过 %graphical-session-manual 的手动服务。
(define graphical-session-set-environment
  (shepherd-action
   (name 'set-environment)
   (procedure
    #~(lambda (_ . args)
        (for-each putenv args)
        (and=> (lookup-service 'graphical-session) #$start-service-quietly)
        (for-each-service
         (lambda (service)
           (when (and (not (memq (service-canonical-name service)
                                 '#$%graphical-session-manual))
                      (#$requires-graphical-session? service)
                      (service-enabled? service)
                      (not (service-running? service)))
             (#$start-service-quietly service))))))
   (documentation
    "Set environment variables in Shepherd and start the services that require the graphical session.")))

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
