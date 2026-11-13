# SPDX-FileCopyrightText: 2026 BrokenShine <xchai404@gmail.com>
#
# SPDX-License-Identifier: MIT

"""kitty 自定义标签栏：左/右边缘按 tmux 侧栏风格绘制。"""

import os

from kitty.constants import is_wayland
from kitty.fast_data_types import (
    GLFW_MOUSE_BUTTON_LEFT,
    GLFW_PRESS,
    GLFW_RELEASE,
    LEFT_EDGE,
    Screen,
    get_boss,
    get_options,
    pt_to_px,
    set_options,
    set_tab_bar_render_data,
    wcswidth,
)
from kitty.options.types import TabBarMarginHeight
from kitty.types import WindowGeometry
from kitty.rgb import alpha_blend, color_as_int
from kitty.tab_bar import (
    DrawData,
    ExtraData,
    TabAccessor,
    TabBarData,
    apply_title_template,
    as_rgb,
    draw_attributed_string,
    draw_tab_with_powerline,
)


def _signed(value: int) -> int:
    value = int(value)
    return value - (1 << 32) if value > (1 << 31) else value


# ponytail: kitty 的垂直栏最小宽度是 title_cols + 8 列。收起时用负 inner margin
# 让内容区从约 4 列处开始，再由 layout 补丁把 tab bar 的渲染/命中区域缩到 4 列。
def _apply_collapsed_margin() -> None:
    opts = get_options()
    if opts is None:
        return
    collapsed = getattr(opts, 'tab_title_max_length', 0) <= 1
    desired = TabBarMarginHeight(0, -32) if collapsed else TabBarMarginHeight(0, 0)
    try:
        opts.tab_bar_margin_height = desired
        set_options(opts, is_wayland(opts), False, False)
    except Exception:
        pass


def _truncate(text: str, max_cells: int) -> str:
    """按终端单元格宽度截断，超长时保留省略号。"""
    if max_cells <= 0:
        return ''
    if wcswidth(text) <= max_cells:
        return text
    out: list[str] = []
    used = 0
    for ch in text:
        width = max(0, wcswidth(ch))
        if used + width > max_cells - 1:
            break
        out.append(ch)
        used += width
    return ''.join(out) + '…'


def _tab_cwd(tab: TabBarData) -> str:
    if tab.tab_id < 0:
        return ''
    try:
        return TabAccessor(tab.tab_id).active_wd
    except Exception:
        return ''


def _short_cwd(cwd: str) -> str:
    if not cwd:
        return ''
    home = os.path.expanduser('~')
    if cwd.rstrip('/') == home:
        return '~'
    return os.path.basename(cwd.rstrip('/')) or cwd


def _git_branch(cwd: str) -> str:
    if not cwd:
        return ''
    path = os.path.abspath(cwd)
    while True:
        git_path = os.path.join(path, '.git')
        try:
            if os.path.isdir(git_path):
                head_path = os.path.join(git_path, 'HEAD')
                with open(head_path, encoding='utf-8') as f:
                    head = f.read().strip()
                return head[16:] if head.startswith('ref: refs/heads/') else head[:7]
        except OSError:
            return ''
        parent = os.path.dirname(path)
        if parent == path:
            return ''
        path = parent


def _total_tabs(draw_data: DrawData) -> int:
    try:
        tm = get_boss().os_window_map.get(draw_data.os_window_id)
        return max(1, len(tm.tab_bar.last_laid_out_tabs)) if tm else 1
    except Exception:
        return 1


def _row_height(screen: Screen, draw_data: DrawData) -> int:
    return max(1, min(2, screen.lines // _total_tabs(draw_data)))


def _sidebar_bg(draw_data: DrawData):
    """侧栏底色：跟随主题背景做轻微偏移，深色主题略亮、浅色主题略暗。"""
    bg = draw_data.default_bg
    fg = draw_data.inactive_fg
    lum = (0.299 * bg.red + 0.587 * bg.green + 0.114 * bg.blue) / 255
    return alpha_blend(fg, bg, 0.07 if lum < 0.5 else 0.05)


def _visible_left(screen: Screen, draw_data: DrawData) -> int:
    try:
        tm = get_boss().os_window_map.get(draw_data.os_window_id)
        if tm:
            g = tm.tab_bar.window_geometry
            cw = max(1, tm.tab_bar.cell_width)
            left = _signed(g.left)
            if left < 0:
                return min(screen.columns - 1, max(0, (-left + cw - 1) // cw))
    except Exception:
        pass
    return 0


def _draw_collapse_button(screen: Screen, draw_data: DrawData, border_x: int, collapsed: bool) -> None:
    row = screen.lines // 2
    bg = alpha_blend(draw_data.inactive_fg, _sidebar_bg(draw_data), 0.10)
    screen.cursor.x = border_x
    screen.cursor.y = row
    screen.cursor.bg = as_rgb(color_as_int(bg))
    screen.cursor.fg = as_rgb(int(draw_data.inactive_fg))
    screen.cursor.bold = False
    if draw_data.tab_bar_edge == 'left':
        glyph = '›' if collapsed else '‹'
    else:
        glyph = '‹' if collapsed else '›'
    screen.draw(glyph)


def _draw_prefix_status(
    screen: Screen, draw_data: DrawData, left: int, width: int, total: int, row_height: int, sidebar_bg
) -> None:
    if total * row_height + 1 > screen.lines:
        return
    y = screen.lines - 1
    mode = get_boss().mappings.current_keyboard_mode_name
    screen.cursor.y = y
    screen.cursor.x = left
    screen.cursor.bold = False
    if mode:
        try:
            red = get_options().color1
            bg = color_as_int(red)
        except Exception:
            bg = 0xBA1A1A
        screen.cursor.bg = as_rgb(bg)
        screen.cursor.fg = as_rgb(int(draw_data.active_fg))
        screen.cursor.bold = True
        screen.draw(' ' * width)
        label = 'PREFIX' if width >= len('PREFIX') else 'P'
        screen.cursor.x = left + max(0, (width - len(label)) // 2)
        screen.draw(label)
    else:
        screen.cursor.bg = as_rgb(color_as_int(draw_data.default_bg))
        screen.cursor.fg = as_rgb(int(draw_data.inactive_fg))
        screen.draw(' ' * width)
        label = 'ctrl+b' if width >= len('ctrl+b') else '^b'
        screen.cursor.x = left + max(0, (width - len(label)) // 2)
        screen.draw(label)
    screen.cursor.bg = 0
    screen.cursor.fg = 0


def _vertical_tab(
    draw_data: DrawData,
    screen: Screen,
    tab: TabBarData,
    max_tab_length: int,
    index: int,
) -> int:
    columns = screen.columns
    left = 0 if draw_data.tab_bar_edge == 'left' else 1
    border_x = columns - 1 if draw_data.tab_bar_edge == 'left' else 0
    sidebar_bg = _sidebar_bg(draw_data)
    collapsed = draw_data.max_tab_title_length <= 1
    if collapsed:
        left = max(left, _visible_left(screen, draw_data))
        width = max(1, columns - left - 1)
    else:
        width = max(1, min(max_tab_length, columns - 1))
    total = _total_tabs(draw_data)
    row_height = _row_height(screen, draw_data)
    count = f'[{tab.num_windows}]'
    row = screen.cursor.y

    if index == 1:
        border = alpha_blend(draw_data.inactive_fg, sidebar_bg, 0.28)
        # 先整屏铺侧栏底色，空白区域才不会退回终端背景色
        screen.cursor.fg = 0
        screen.cursor.bg = as_rgb(color_as_int(sidebar_bg))
        for y in range(screen.lines):
            screen.cursor.x = left
            screen.cursor.y = y
            screen.draw(' ' * max(1, columns - left))
        screen.cursor.bg = as_rgb(color_as_int(border))
        for y in range(screen.lines):
            screen.cursor.x = border_x
            screen.cursor.y = y
            screen.draw(' ')
        screen.cursor.y = row
        _draw_collapse_button(screen, draw_data, border_x, collapsed)

    if collapsed:
        row_bg = alpha_blend(draw_data.inactive_fg, sidebar_bg, 0.68) if tab.is_active else sidebar_bg
        screen.cursor.x = left
        screen.cursor.y = row
        screen.cursor.bg = as_rgb(color_as_int(row_bg))
        screen.cursor.fg = as_rgb(int(draw_data.active_fg if tab.is_active else draw_data.inactive_fg))
        screen.cursor.bold = tab.is_active
        screen.draw(' ' * width)
        label = f'{index}'
        screen.cursor.x = left + max(1, (width - len(label)) // 2)
        screen.draw(label)
        screen.cursor.y = row
    else:
        active_bg = alpha_blend(draw_data.inactive_fg, sidebar_bg, 0.68) if tab.is_active else sidebar_bg
        text_fg = int(draw_data.active_fg) if tab.is_active else int(draw_data.inactive_fg)
        screen.cursor.x = left
        screen.cursor.y = row
        screen.cursor.bg = as_rgb(color_as_int(active_bg))
        screen.cursor.fg = as_rgb(text_fg)
        screen.cursor.bold = tab.is_active
        screen.draw(' ' * width)
        if row_height >= 2:
            screen.cursor.y = row + 1
            screen.cursor.x = left
            screen.draw(' ' * width)
            screen.cursor.y = row

        # 序号固定占两列，右侧留一列再接标题。
        screen.cursor.x = left + 1
        screen.cursor.bold = False
        screen.draw(f'{index:>2}')

        count_start = max(left + 4, left + width - len(count) - 1)
        title_width = max(1, count_start - left - 4)
        screen.cursor.x = left + 3
        screen.cursor.fg = as_rgb(text_fg)
        screen.cursor.bold = tab.is_active
        title = _truncate(apply_title_template(draw_data, tab, index, title_width), title_width)
        draw_attributed_string(title, screen)
        remaining = max(0, count_start - screen.cursor.x - 1)
        if remaining:
            screen.cursor.bg = as_rgb(color_as_int(active_bg))
            screen.cursor.fg = as_rgb(text_fg)
            screen.draw(' ' * remaining)
        screen.cursor.x = count_start
        screen.cursor.bold = False
        screen.cursor.fg = as_rgb(text_fg)
        screen.draw(count)

        if row_height >= 2:
            cwd = _tab_cwd(tab)
            detail = _short_cwd(cwd)
            branch = _git_branch(cwd)
            if branch:
                detail = f'{detail} · {branch}' if detail else branch
            if detail:
                detail_fg = alpha_blend(draw_data.active_fg if tab.is_active else draw_data.inactive_fg,
                                        active_bg, 0.78)
                screen.cursor.y = row + 1
                screen.cursor.x = left + 3
                screen.cursor.fg = as_rgb(color_as_int(detail_fg))
                screen.cursor.bold = False
                screen.draw(_truncate(detail, max(1, width - 4)))
        screen.cursor.y = row

    screen.cursor.bg = 0
    screen.cursor.fg = 0
    _draw_prefix_status(screen, draw_data, left, width, total, row_height, sidebar_bg)
    return width


def _toggle_collapse(tm) -> None:
    try:
        opts = get_options()
        collapsed = opts.tab_title_max_length <= 1
        target = 24 if collapsed else 1
        opts.tab_title_max_length = target
        set_options(opts, is_wayland(opts), False, False)
        _apply_collapsed_margin()
        tm.apply_options()
        tm.resize()
    except Exception:
        pass


def _patch_tab_bar_hit_test() -> None:
    try:
        from kitty.tab_bar import TabBar
    except Exception:
        return
    if getattr(TabBar, '_vertical_sidebar_hit_patched', False):
        return

    def tab_id_at(self, x, y):
        if not self.laid_out_once:
            return 0
        g = self.window_geometry
        left = _signed(g.left)
        if not (left <= x < g.right and g.top <= y < g.bottom):
            return 0
        col = (x - left) // self.cell_width
        row = (y - g.top) // self.cell_height
        for te in self.tab_extents:
            if te.contains(col, row):
                return te.tab_id
        return 0

    TabBar.tab_id_at = tab_id_at
    TabBar._vertical_sidebar_hit_patched = True


def _patch_tab_bar_layout() -> None:
    try:
        from kitty.tab_bar import TabBar
    except Exception:
        return
    if getattr(TabBar, '_vertical_sidebar_layout_patched', False):
        return
    original = TabBar.layout

    def layout(self):
        original(self)
        try:
            opts = get_options()
            if self.is_vertical and getattr(opts, 'tab_title_max_length', 0) <= 1:
                g = self.window_geometry
                if g.left == 0:
                    inner = getattr(opts.tab_bar_margin_height, 'inner', 0)
                    # visible width is the tab bar right edge plus the negative inner margin
                    try:
                        inner_px = int(pt_to_px(inner, self.os_window_id))
                    except Exception:
                        inner_px = 0
                    visible_right = max(1, g.right + inner_px)
                    cols = max(1, visible_right // max(1, self.cell_width))
                    self.screen.resize(self.screen.lines, cols)
                    self.window_geometry = WindowGeometry(0, g.top, cols * self.cell_width, g.bottom, cols, self.screen.lines)
                    set_tab_bar_render_data(self.os_window_id, self.screen, *self.window_geometry[:4])
        except Exception:
            pass

    TabBar.layout = layout
    TabBar._vertical_sidebar_layout_patched = True


def _patch_mouse_handler() -> None:
    try:
        from kitty.tabs import TabManager, set_tab_being_dragged
    except Exception:
        return
    if getattr(TabManager, '_vertical_sidebar_mouse_patched', False):
        return
    original = TabManager.handle_tab_bar_mouse

    def handle_tab_bar_mouse(self, x, y, button, modifiers, action):
        if button == GLFW_MOUSE_BUTTON_LEFT and action in (GLFW_PRESS, GLFW_RELEASE):
            try:
                tb = self.tab_bar
                if tb.is_vertical:
                    g = tb.window_geometry
                    cw, ch = tb.cell_width, tb.cell_height
                    border_x = tb.screen.columns - 1 if tb.tab_bar_edge == LEFT_EDGE else 0
                    row = tb.screen.lines // 2
                    cx = int((x - _signed(g.left)) // cw)
                    cy = int((y - g.top) // ch)
                    if abs(cx - border_x) <= 1 and abs(cy - row) <= 1:
                        if action == GLFW_PRESS:
                            return
                        _toggle_collapse(self)
                        set_tab_being_dragged()
                        return
            except Exception:
                pass
        return original(self, x, y, button, modifiers, action)

    TabManager.handle_tab_bar_mouse = handle_tab_bar_mouse
    TabManager._vertical_sidebar_mouse_patched = True


_patch_tab_bar_hit_test()
_patch_tab_bar_layout()
_patch_mouse_handler()
_apply_collapsed_margin()


def draw_tab(
    draw_data: DrawData,
    screen: Screen,
    tab: TabBarData,
    before: int,
    max_tab_length: int,
    index: int,
    is_last: bool,
    extra_data: ExtraData,
) -> int:
    if draw_data.tab_bar_edge not in ('left', 'right'):
        return draw_tab_with_powerline(draw_data, screen, tab, before, max_tab_length, index, is_last, extra_data)
    return _vertical_tab(draw_data, screen, tab, max_tab_length, index)
