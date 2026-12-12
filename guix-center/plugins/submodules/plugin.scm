;; 子模块插件
;; 更新与推送 .gitmodules 里的子模块
(guix-center-plugin
 (id 'submodules)
 (version 1)
 (title (zh-CN "子模块") (en "Submodules"))
 (icon "server")
 (page (order 50))
 (scan (exec "scan"))
 (actions
  (list (action (id 'update) (title (zh-CN "更新子模块")) (exec "update"))
        (action (id 'push-submodules) (title (zh-CN "推送子模块")) (exec "push-submodules"))
        (action (id 'push) (title (zh-CN "推送并 bump")) (exec "push")))))
