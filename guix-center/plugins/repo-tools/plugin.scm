;; 仓库工具插件
;; 不部署仓库的维护动作：ISO、格式化、目录树、补签、密钥扫描、清理产物
(guix-center-plugin
 (id 'repo-tools)
 (version 1)
 (title (zh-CN "仓库工具") (en "Repo tools"))
 (icon "terminal")
 (scan (exec "scan"))
 (actions
  (list (action (id 'build-iso) (title (zh-CN "构建 ISO")) (exec "build-iso"))
        (action (id 'format) (title (zh-CN "格式化文档")) (exec "format"))
        (action (id 'structor) (title (zh-CN "刷新目录树")) (exec "structor"))
        (action (id 'resign) (title (zh-CN "补签提交")) (exec "resign"))
        (action (id 'secret-scan) (title (zh-CN "密钥扫描")) (exec "secret-scan"))
        (action (id 'reuse) (title (zh-CN "补 SPDX 头")) (exec "reuse"))
        (action (id 'clean-artifacts) (title (zh-CN "清理产物")) (exec "clean-artifacts")))))
