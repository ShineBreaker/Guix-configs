;; 可变配置插件
;; dotfiles/mutable 的 Stow 部署：scan 汇报链接状态，deploy/retract/restow/adopt 执行
(guix-center-plugin
 (id 'mutable-stow)
 (version 1)
 (title (zh-CN "可变配置") (en "Mutable dotfiles"))
 (icon "files")
 (page (order 60))
 (scan (exec "scan"))
 (actions
  (list (action (id 'deploy) (title (zh-CN "部署")) (exec "deploy"))
        (action (id 'retract) (title (zh-CN "撤出")) (exec "retract"))
        (action (id 'restow) (title (zh-CN "重建")) (exec "restow"))
        (action (id 'adopt) (title (zh-CN "收养")) (exec "adopt")))))
