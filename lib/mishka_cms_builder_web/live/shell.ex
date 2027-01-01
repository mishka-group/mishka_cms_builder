# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.Shell do
  @moduledoc """
  The editor's chrome that does not depend on what is being edited: the top bar's frame and its
  back link, title block, buttons, dividers, status chips, saved state, zoom control and avatars; the resizable side panel and rail frames with
  their tabs, collapse rails and `PbGrip` handles; and the ⌘K command palette.

  Every part takes what it shows as attributes and sends plain events, so any editor can draw it
  around its own document. `MishkaCmsBuilderWeb.Live.Panels` fills these frames with the page
  editor's palette, inspector, layers and top bar controls, and
  `MishkaCmsBuilderWeb.Live.BuilderLive` draws the command palette.
  """
  use Phoenix.Component
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsBuilder.Presence
  alias MishkaCmsBuilderWeb.Live.Panels
  alias MishkaCmsCore.Builder.Descriptor
  alias MishkaCmsCore.Builder.Kind.Info
  alias MishkaCmsCore.CoreComponents
  alias MishkaCmsCore.Sidebar
  alias Phoenix.LiveView.JS

  # The design tokens, one `[--pb-<name>:light-dark(<light>,<dark>)]` each, light first. A token
  # whose two values are the same is written once.
  @tokens ~w"""
  [--pb-chrome:light-dark(#ffffff,#141414)]
  [--pb-toolbox:light-dark(#ffffff,#141414)]
  [--pb-inspector:light-dark(#ffffff,#141414)]
  [--pb-float:light-dark(#ffffff,#141414)]
  [--pb-work:light-dark(#f6f5f2,#1e1d1a)]
  [--pb-work-canvas:light-dark(#f7f6f2,#1d1c19)]
  [--pb-fill:light-dark(#f2f1ec,#21201c)]
  [--pb-fill-2:light-dark(#f4f3ee,#201f1b)]
  [--pb-hover:light-dark(#f7f6f3,#1d1c19)]
  [--pb-subtle:light-dark(#faf9f6,#1a1917)]
  [--pb-toast:light-dark(#17161a,#2e2c33)]
  [--pb-scrim:#17161a]
  [--pb-inverse:light-dark(#17161a,#d8d7db)]
  [--pb-inverse-hover:light-dark(#2e2c33,#c6c4ca)]
  [--pb-on-inverse:light-dark(#ffffff,#141414)]
  [--pb-toast-action:#ffffff]
  [--pb-toast-action-hover:#f2f1ec]
  [--pb-border:light-dark(#ecebe6,#262521)]
  [--pb-border-strong:light-dark(#e6e4de,#2d2b26)]
  [--pb-divider:light-dark(#f0efea,#23221e)]
  [--pb-divider-2:light-dark(#f5f4f0,#1f1e1a)]
  [--pb-border-hover:light-dark(#c9c6bd,#47443d)]
  [--pb-border-dashed:light-dark(#dedbd3,#35332c)]
  [--pb-border-dashed-2:light-dark(#e0ddd5,#33312a)]
  [--pb-handle:light-dark(#cfcdc6,#403f39)]
  [--pb-dot:light-dark(#d9d6ce,#393730)]
  [--pb-ink:light-dark(#17161a,#d8d7db)]
  [--pb-text:light-dark(#1b1a18,#d5d5d3)]
  [--pb-text-code:light-dark(#23221e,#cfcecb)]
  [--pb-text-2:light-dark(#3a382f,#bebcb4)]
  [--pb-text-3:light-dark(#5c5a54,#a19f9a)]
  [--pb-text-muted:light-dark(#6d6a63,#94918b)]
  [--pb-text-hint:light-dark(#6f6d68,#918f8b)]
  [--pb-text-muted-2:light-dark(#7a776f,#908d86)]
  [--pb-text-muted-3:light-dark(#8a877f,#8d8a83)]
  [--pb-text-faint-2:light-dark(#9a978f,#8b8881)]
  [--pb-text-faint:light-dark(#a8a5a0,#8a8780)]
  [--pb-text-disabled:light-dark(#c3c0b8,#4c4942)]
  [--pb-on-signal:light-dark(#ffffff,#141414)]
  [--pb-focus:light-dark(#4f4bcc,#9e9bff)]
  [--pb-focus-strong:light-dark(#3f3bb8,#aca8ff)]
  [--pb-focus-ink:light-dark(#2e2b6b,#c0bef3)]
  [--pb-focus-from:light-dark(#6d69e6,#8582eb)]
  [--pb-focus-dot:light-dark(#6f6bf0,#837fef)]
  [--pb-focus-glow:light-dark(#8b87ea,#6f6cbf)]
  [--pb-focus-line:light-dark(#dcdbf5,#302f45)]
  [--pb-focus-line-2:light-dark(#d9d6f5,#35324c)]
  [--pb-focus-line-3:light-dark(#c3c1f0,#44426a)]
  [--pb-focus-line-4:light-dark(#c9c6f2,#403e63)]
  [--pb-focus-hover:light-dark(#e4e2f7,#2b2a3b)]
  [--pb-focus-soft:light-dark(#f2f1fc,#1f1e28)]
  [--pb-focus-soft-2:light-dark(#eeedfb,#22212d)]
  [--pb-focus-soft-3:light-dark(#f4f3fd,#1e1d25)]
  [--pb-focus-soft-hover:light-dark(#e9e7fa,#272636)]
  [--pb-success:light-dark(#177a53,#59ac8c)]
  [--pb-success-2:light-dark(#21704a,#6bad8d)]
  [--pb-success-solid:light-dark(#1f9d6b,#309a70)]
  [--pb-success-dot:light-dark(#2f8a57,#519d73)]
  [--pb-success-soft:light-dark(#e6f6ee,#15231c)]
  [--pb-success-soft-2:light-dark(#f1f9f4,#161d19)]
  [--pb-success-line:light-dark(#cfe6d8,#203328)]
  [--pb-success-line-2:light-dark(#e3f1e9,#1a261f)]
  [--pb-warning:light-dark(#7a5200,#c3a15c)]
  [--pb-warning-2:light-dark(#5c4300,#c6b179)]
  [--pb-warning-3:light-dark(#8a5514,#c59861)]
  [--pb-warning-4:light-dark(#a5691a,#b98644)]
  [--pb-warning-5:light-dark(#b45309,#dd8b4d)]
  [--pb-warning-solid:light-dark(#cf8a24,#a46a15)]
  [--pb-warning-solid-2:light-dark(#d68a1c,#a9690c)]
  [--pb-warning-hit:light-dark(#e3b341,#795100)]
  [--pb-warning-soft:light-dark(#fdf8ea,#1e1a0e)]
  [--pb-warning-soft-2:light-dark(#fdf3e3,#251d0f)]
  [--pb-warning-soft-3:light-dark(#fbf1df,#271f10)]
  [--pb-warning-soft-4:light-dark(#fffaf0,#1c1810)]
  [--pb-warning-line:light-dark(#f0e1b8,#3a2d0b)]
  [--pb-warning-line-2:light-dark(#efe1bd,#392d0f)]
  [--pb-warning-line-3:light-dark(#e8d6a8,#45360f)]
  [--pb-warning-line-4:light-dark(#f0e3c9,#352a15)]
  [--pb-danger:light-dark(#a23a52,#e992a6)]
  [--pb-danger-2:light-dark(#a3554f,#ca8883)]
  [--pb-danger-3:light-dark(#9a3412,#f49f82)]
  [--pb-danger-4:light-dark(#c2410c,#f98c60)]
  [--pb-danger-5:light-dark(#c0473d,#eb857c)]
  [--pb-danger-count:light-dark(#c3373c,#ff8a8e)]
  [--pb-danger-solid:light-dark(#d64545,#f77d7d)]
  [--pb-danger-soft:light-dark(#fdf4f6,#221a1c)]
  [--pb-danger-soft-2:light-dark(#fbeaee,#2e1f23)]
  [--pb-danger-soft-3:light-dark(#fdf3f1,#241b19)]
  [--pb-danger-soft-4:light-dark(#fdf2f1,#251c1b)]
  [--pb-danger-soft-5:light-dark(#f8e1dc,#392622)]
  [--pb-danger-line:light-dark(#f0d5dc,#442d33)]
  [--pb-danger-line-2:light-dark(#f0dcd8,#3c2b28)]
  [--pb-danger-line-3:light-dark(#f6d8d2,#442b26)]
  [--pb-subtle-2:light-dark(#fbfaf7,#191916)]
  [--pb-focus-from-2:light-dark(#625ee0,#8e8af8)]
  [--pb-focus-ink-2:light-dark(#4a46b8,#a4a1ff)]
  [--pb-focus-line-5:light-dark(#dcdaf7,#312f48)]
  [--pb-focus-soft-4:light-dark(#faf9ff,#19181d)]
  [--pb-focus-soft-5:light-dark(#efeefc,#21212c)]
  [--pb-focus-soft-6:light-dark(#efeefb,#22212c)]
  [--pb-focus-cool:light-dark(#3d55b8,#8ca0f3)]
  [--pb-focus-cool-soft:light-dark(#eef1fb,#1e2028)]
  [--pb-focus-cool-solid:light-dark(#2f6fd0,#6b9cf0)]
  [--pb-focus-cool-line:light-dark(#c9d6f3,#2a3350)]
  [--pb-purple:light-dark(#7e2f95,#d9a3ec)]
  [--pb-purple-solid:light-dark(#9b3fb5,#c77fe0)]
  [--pb-purple-soft:light-dark(#f7eefa,#241b28)]
  [--pb-purple-line:light-dark(#e6cdee,#45304e)]
  [--pb-teal:light-dark(#0b6e6b,#74cdc7)]
  [--pb-teal-solid:light-dark(#0f8a86,#3fb3ad)]
  [--pb-teal-soft:light-dark(#e8f6f5,#152321)]
  [--pb-teal-line:light-dark(#bfe3e0,#1f3e3b)]
  [--pb-pink:light-dark(#a8316d,#f0a3c7)]
  [--pb-pink-solid:light-dark(#c93d84,#e57aad)]
  [--pb-pink-soft:light-dark(#fcedf4,#2a1a22)]
  [--pb-pink-line:light-dark(#f1cde0,#4a2b3a)]
  [--pb-success-soft-3:light-dark(#edf7f1,#171f1a)]
  [--pb-success-soft-4:light-dark(#e9f6ef,#17211c)]
  [--pb-success-soft-5:light-dark(#f3f8f4,#181d19)]
  [--pb-success-line-3:light-dark(#bfe0cd,#213d2d)]
  [--pb-warning-6:light-dark(#8a5a00,#c1994d)]
  [--pb-warning-solid-3:light-dark(#e0a23a,#8d5902)]
  [--pb-warning-soft-5:light-dark(#fdf3dc,#261e0a)]
  [--pb-warning-soft-6:light-dark(#fbf0e3,#281f14)]
  [--pb-danger-6:light-dark(#7a3a48,#d7a1ad)]
  [--pb-danger-solid-2:light-dark(#c8546d,#d9788d)]
  [--pb-danger-soft-6:light-dark(#fbeef1,#291e20)]
  [--pb-code:#17161a]
  [--pb-code-2:#1b1a1f]
  [--pb-code-deep:#141317]
  [--pb-code-grip:#1d1b21]
  [--pb-code-hover:#232128]
  [--pb-code-line:#262429]
  [--pb-code-line-2:#232228]
  [--pb-code-raised:#2e2c33]
  [--pb-code-handle:#4a4852]
  [--pb-code-text-faint:#7e7c86]
  [--pb-code-text-muted:#a3a1ad]
  [--pb-code-text:#c9c7d1]
  [--pb-code-focus:#8b86ff]
  [--pb-code-violet:#bdb9ff]
  [--pb-code-success-soft:#1f2b25]
  [--pb-code-success:#8ee0b8]
  [--pb-code-success-solid:#2f7d5b]
  [--pb-code-success-hover:#37916a]
  [--pb-code-warning:#e0bd80]
  [--pb-code-danger-soft:#2a1f1f]
  [--pb-code-danger-line:#3a2a2a]
  [--pb-code-danger:#e2938a]
  [--pb-code-idle:#6f6d68]
  [--pb-code-white:#ffffff]
  [--pb-code-text-dim:#8b8995]
  [--pb-code-text-bright:#e8e6f0]
  [--pb-code-text-log:#e9e7f5]
  [--pb-code-hover-2:#2a2830]
  [--pb-code-hover-3:#1f1d24]
  [--pb-code-chosen:#262430]
  [--pb-code-tabs:#221f27]
  [--pb-code-tab-on:#312d3d]
  [--pb-code-success-chip:#1f3a2d]
  [--pb-code-danger-chip:#3a2228]
  [--pb-code-warning-chip:#3a3020]
  [--pb-code-focus-chip:#27264a]
  [--pb-code-danger-text:#f0a3b4]
  [--pb-code-warning-text:#f0cb84]
  [--pb-scroll:light-dark(#cfcdc6,#403f39)]
  [--pb-scroll-hover:light-dark(#b8b5ab,#53514a)]
  """

  @forced_colours ~w"""
  forced-colors:[--pb-chrome:Canvas]
  forced-colors:[--pb-toolbox:Canvas]
  forced-colors:[--pb-inspector:Canvas]
  forced-colors:[--pb-float:Canvas]
  forced-colors:[--pb-work:Canvas]
  forced-colors:[--pb-work-canvas:Canvas]
  forced-colors:[--pb-fill:Canvas]
  forced-colors:[--pb-fill-2:Canvas]
  forced-colors:[--pb-hover:Canvas]
  forced-colors:[--pb-subtle:Canvas]
  forced-colors:[--pb-toast:Canvas]
  forced-colors:[--pb-scrim:Canvas]
  forced-colors:[--pb-inverse:ButtonFace]
  forced-colors:[--pb-inverse-hover:ButtonFace]
  forced-colors:[--pb-on-inverse:ButtonText]
  forced-colors:[--pb-toast-action:Canvas]
  forced-colors:[--pb-toast-action-hover:Canvas]
  forced-colors:[--pb-border:GrayText]
  forced-colors:[--pb-border-strong:GrayText]
  forced-colors:[--pb-divider:GrayText]
  forced-colors:[--pb-divider-2:GrayText]
  forced-colors:[--pb-border-hover:GrayText]
  forced-colors:[--pb-border-dashed:GrayText]
  forced-colors:[--pb-border-dashed-2:GrayText]
  forced-colors:[--pb-handle:GrayText]
  forced-colors:[--pb-dot:GrayText]
  forced-colors:[--pb-ink:CanvasText]
  forced-colors:[--pb-text:CanvasText]
  forced-colors:[--pb-text-code:CanvasText]
  forced-colors:[--pb-text-2:CanvasText]
  forced-colors:[--pb-text-3:CanvasText]
  forced-colors:[--pb-text-muted:GrayText]
  forced-colors:[--pb-text-hint:GrayText]
  forced-colors:[--pb-text-muted-2:GrayText]
  forced-colors:[--pb-text-muted-3:GrayText]
  forced-colors:[--pb-text-faint-2:GrayText]
  forced-colors:[--pb-text-faint:GrayText]
  forced-colors:[--pb-text-disabled:GrayText]
  forced-colors:[--pb-on-signal:HighlightText]
  forced-colors:[--pb-focus:Highlight]
  forced-colors:[--pb-focus-strong:Highlight]
  forced-colors:[--pb-focus-ink:Highlight]
  forced-colors:[--pb-focus-from:Highlight]
  forced-colors:[--pb-focus-dot:Highlight]
  forced-colors:[--pb-focus-glow:Highlight]
  forced-colors:[--pb-focus-line:GrayText]
  forced-colors:[--pb-focus-line-2:GrayText]
  forced-colors:[--pb-focus-line-3:GrayText]
  forced-colors:[--pb-focus-line-4:GrayText]
  forced-colors:[--pb-focus-hover:Canvas]
  forced-colors:[--pb-focus-soft:Canvas]
  forced-colors:[--pb-focus-soft-2:Canvas]
  forced-colors:[--pb-focus-soft-3:Canvas]
  forced-colors:[--pb-focus-soft-hover:Canvas]
  forced-colors:[--pb-success:CanvasText]
  forced-colors:[--pb-success-2:CanvasText]
  forced-colors:[--pb-success-solid:CanvasText]
  forced-colors:[--pb-success-dot:CanvasText]
  forced-colors:[--pb-success-soft:Canvas]
  forced-colors:[--pb-success-soft-2:Canvas]
  forced-colors:[--pb-success-line:GrayText]
  forced-colors:[--pb-success-line-2:GrayText]
  forced-colors:[--pb-warning:CanvasText]
  forced-colors:[--pb-warning-2:CanvasText]
  forced-colors:[--pb-warning-3:CanvasText]
  forced-colors:[--pb-warning-4:CanvasText]
  forced-colors:[--pb-warning-5:CanvasText]
  forced-colors:[--pb-warning-solid:CanvasText]
  forced-colors:[--pb-warning-solid-2:CanvasText]
  forced-colors:[--pb-warning-hit:CanvasText]
  forced-colors:[--pb-warning-soft:Canvas]
  forced-colors:[--pb-warning-soft-2:Canvas]
  forced-colors:[--pb-warning-soft-3:Canvas]
  forced-colors:[--pb-warning-soft-4:Canvas]
  forced-colors:[--pb-warning-line:GrayText]
  forced-colors:[--pb-warning-line-2:GrayText]
  forced-colors:[--pb-warning-line-3:GrayText]
  forced-colors:[--pb-warning-line-4:GrayText]
  forced-colors:[--pb-danger:CanvasText]
  forced-colors:[--pb-danger-2:CanvasText]
  forced-colors:[--pb-danger-3:CanvasText]
  forced-colors:[--pb-danger-4:CanvasText]
  forced-colors:[--pb-danger-5:CanvasText]
  forced-colors:[--pb-danger-count:CanvasText]
  forced-colors:[--pb-danger-solid:CanvasText]
  forced-colors:[--pb-danger-soft:Canvas]
  forced-colors:[--pb-danger-soft-2:Canvas]
  forced-colors:[--pb-danger-soft-3:Canvas]
  forced-colors:[--pb-danger-soft-4:Canvas]
  forced-colors:[--pb-danger-soft-5:Canvas]
  forced-colors:[--pb-danger-line:GrayText]
  forced-colors:[--pb-danger-line-2:GrayText]
  forced-colors:[--pb-danger-line-3:GrayText]
  forced-colors:[--pb-subtle-2:Canvas]
  forced-colors:[--pb-focus-from-2:Highlight]
  forced-colors:[--pb-focus-ink-2:Highlight]
  forced-colors:[--pb-focus-line-5:GrayText]
  forced-colors:[--pb-focus-soft-4:Canvas]
  forced-colors:[--pb-focus-soft-5:Canvas]
  forced-colors:[--pb-focus-soft-6:Canvas]
  forced-colors:[--pb-focus-cool:Highlight]
  forced-colors:[--pb-focus-cool-soft:Canvas]
  forced-colors:[--pb-focus-cool-solid:CanvasText]
  forced-colors:[--pb-focus-cool-line:GrayText]
  forced-colors:[--pb-purple:CanvasText]
  forced-colors:[--pb-purple-solid:CanvasText]
  forced-colors:[--pb-purple-soft:Canvas]
  forced-colors:[--pb-purple-line:GrayText]
  forced-colors:[--pb-teal:CanvasText]
  forced-colors:[--pb-teal-solid:CanvasText]
  forced-colors:[--pb-teal-soft:Canvas]
  forced-colors:[--pb-teal-line:GrayText]
  forced-colors:[--pb-pink:CanvasText]
  forced-colors:[--pb-pink-solid:CanvasText]
  forced-colors:[--pb-pink-soft:Canvas]
  forced-colors:[--pb-pink-line:GrayText]
  forced-colors:[--pb-success-soft-3:Canvas]
  forced-colors:[--pb-success-soft-4:Canvas]
  forced-colors:[--pb-success-soft-5:Canvas]
  forced-colors:[--pb-success-line-3:GrayText]
  forced-colors:[--pb-warning-6:CanvasText]
  forced-colors:[--pb-warning-solid-3:CanvasText]
  forced-colors:[--pb-warning-soft-5:Canvas]
  forced-colors:[--pb-warning-soft-6:Canvas]
  forced-colors:[--pb-danger-6:CanvasText]
  forced-colors:[--pb-danger-solid-2:CanvasText]
  forced-colors:[--pb-danger-soft-6:Canvas]
  forced-colors:[--pb-code:Canvas]
  forced-colors:[--pb-code-2:Canvas]
  forced-colors:[--pb-code-deep:Canvas]
  forced-colors:[--pb-code-grip:Canvas]
  forced-colors:[--pb-code-hover:Canvas]
  forced-colors:[--pb-code-line:GrayText]
  forced-colors:[--pb-code-line-2:GrayText]
  forced-colors:[--pb-code-raised:Canvas]
  forced-colors:[--pb-code-handle:GrayText]
  forced-colors:[--pb-code-text-faint:CanvasText]
  forced-colors:[--pb-code-text-muted:CanvasText]
  forced-colors:[--pb-code-text:CanvasText]
  forced-colors:[--pb-code-focus:Highlight]
  forced-colors:[--pb-code-violet:CanvasText]
  forced-colors:[--pb-code-success-soft:Canvas]
  forced-colors:[--pb-code-success:CanvasText]
  forced-colors:[--pb-code-success-solid:CanvasText]
  forced-colors:[--pb-code-success-hover:CanvasText]
  forced-colors:[--pb-code-warning:CanvasText]
  forced-colors:[--pb-code-danger-soft:Canvas]
  forced-colors:[--pb-code-danger-line:GrayText]
  forced-colors:[--pb-code-danger:CanvasText]
  forced-colors:[--pb-code-idle:GrayText]
  forced-colors:[--pb-code-white:CanvasText]
  forced-colors:[--pb-code-text-dim:CanvasText]
  forced-colors:[--pb-code-text-bright:CanvasText]
  forced-colors:[--pb-code-text-log:CanvasText]
  forced-colors:[--pb-code-hover-2:Canvas]
  forced-colors:[--pb-code-hover-3:Canvas]
  forced-colors:[--pb-code-chosen:Canvas]
  forced-colors:[--pb-code-tabs:Canvas]
  forced-colors:[--pb-code-tab-on:Canvas]
  forced-colors:[--pb-code-success-chip:Canvas]
  forced-colors:[--pb-code-danger-chip:Canvas]
  forced-colors:[--pb-code-warning-chip:Canvas]
  forced-colors:[--pb-code-focus-chip:Canvas]
  forced-colors:[--pb-code-danger-text:CanvasText]
  forced-colors:[--pb-code-warning-text:CanvasText]
  forced-colors:[--pb-scroll:GrayText]
  forced-colors:[--pb-scroll-hover:Highlight]
  """

  @access ~w"""
  [:where(&)_:where(:focus-visible:not(input,textarea,select,[contenteditable]))]:[outline:2px_solid_var(--pb-focus)]
  [:where(&)_:where(:focus-visible)]:[outline-offset:2px]
  motion-reduce:[&_*]:[animation-duration:0.01ms]!
  motion-reduce:[&_*]:[animation-iteration-count:1]!
  motion-reduce:[&_*]:[transition-duration:0.01ms]!
  motion-reduce:[&_*]:[scroll-behavior:auto]!
  [:where(&)_*]:[scrollbar-width:thin]
  [:where(&)_:where(:not(:hover,:focus-within))]:[scrollbar-color:transparent_transparent]
  [:where(&)_:where(:hover,:focus-within)]:[scrollbar-color:var(--pb-scroll)_transparent]
  [:where(&)_*::-webkit-scrollbar]:size-2
  [:where(&)_*::-webkit-scrollbar-track]:bg-transparent
  [:where(&)_*::-webkit-scrollbar-corner]:bg-transparent
  [:where(&)_*::-webkit-scrollbar-thumb]:rounded-full
  [:where(&)_*::-webkit-scrollbar-thumb]:border-2
  [:where(&)_*::-webkit-scrollbar-thumb]:border-solid
  [:where(&)_*::-webkit-scrollbar-thumb]:border-transparent
  [:where(&)_*::-webkit-scrollbar-thumb]:bg-clip-padding
  [:where(&)_:where(:hover,:focus-within)::-webkit-scrollbar-thumb]:bg-(--pb-scroll)
  [:where(&)_*::-webkit-scrollbar-thumb:hover]:bg-(--pb-scroll-hover)
  forced-colors:[:where(&)_*]:[scrollbar-width:auto]!
  forced-colors:[:where(&)_*]:[scrollbar-color:auto]!
  forced-colors:[:where(&)_*::-webkit-scrollbar-thumb]:bg-(--pb-scroll)
  """

  @theme Enum.join(["contents" | @tokens ++ @forced_colours ++ @access], " ")

  @code_scroll "[--pb-scroll:var(--pb-code-handle)] [--pb-scroll-hover:var(--pb-code-text-faint)]"

  @grip_reach "pointer-coarse:relative pointer-coarse:after:absolute pointer-coarse:after:-inset-[14px]"

  @full_bleed "max-[680px]:max-h-none max-[680px]:w-full max-[680px]:!max-w-none max-[680px]:!rounded-none max-[680px]:border-0"

  @toasts [
    success: %{icon: "hero-check-circle", tone: "text-(--pb-code-success)", after: 5000},
    info: %{icon: "hero-information-circle", tone: "text-(--pb-code-violet)", after: 5000},
    warning: %{icon: "hero-exclamation-triangle", tone: "text-(--pb-code-warning)", after: 8000},
    error: %{icon: "hero-x-circle", tone: "text-(--pb-code-danger)", after: 8000}
  ]

  # A toast that offers Undo stays as long as a warning, so there is time to press it.
  @undo_after 8000

  @toast_in {"motion-safe:transition-[opacity,transform] motion-safe:duration-[160ms] ease-out",
             "opacity-0 translate-y-1.5", "opacity-100 translate-y-0"}

  @island "[[data-theme=dark]_&]:[color-scheme:light] [[data-theme=dark]_&]:[filter:invert(0.92)_hue-rotate(180deg)]"

  attr(:dark, :atom,
    values: [:tokens, :filter],
    required: true,
    doc:
      "how the editor goes dark: `:tokens` reads each token's dark value, `:filter` keeps the light values under the page's own invert filter"
  )

  slot(:inner_block, required: true)

  @doc """
  The editor's design tokens, around everything an editor draws: the page, its sheets and its
  overlays. A `display: contents` box, so it adds no layout.

  Every colour of the shared chrome is a token, read as `bg-(--pb-work)`, `text-(--pb-text)` or,
  inside another value, `var(--pb-focus)`; no part of the chrome types a colour of its own. Each
  token holds a light and a dark value (`light-dark()`), and the box's `color-scheme` picks one.

    * Surfaces, in four tiers and two floating ones: `chrome` (the top bar and the toolbar),
      `toolbox` (the left panel), `inspector` (the right rail), `work` and `work-canvas` (the work
      area), `float` (menus, popovers, windows and cards) and `toast` (the dark strip of a
      notice). `fill`, `fill-2`, `hover` and `subtle` are the quiet fills on them, `scrim` the
      shade under a window, and `inverse` the dark button on a light surface (`on-inverse` its
      words).
    * Lines: `border`, `border-strong`, `divider` and the few named for what they draw (`handle`,
      `dot`, `border-dashed`).
    * Words: `ink` and `text` (primary), `text-2` and `text-3` (secondary), `text-muted`, then
      `text-faint` and `text-disabled`; `on-signal` is the words on a filled signal.
    * Four signals and no other colour: `focus` (the violet of what is chosen and of the one
      main action), `success`, `warning` and `danger`, each with its `-soft` fill, its `-line`
      border and its `-solid` dot. A signal is never the only mark: a chip carries its words or
      an icon, a dot sits beside a label or a count.
    * `code-*`: the code drawers and editors, dark in both modes.

  `dark` says how the editor goes dark under `[data-theme=dark]` on `<html>` (the theme toggle,
  kept in `localStorage`). `:tokens` sets `color-scheme: dark`, so each token takes its dark value
  and nothing is filtered: an editor kind's page. `:filter` keeps the light values for a page
  that inverts itself as a whole: the page editor, whose root carries the invert filter. A
  token's dark value is the colour that filter makes of its light one, so a part drawn either way
  looks the same.

  Also here, once for every editor: under `forced-colors: active` each token maps to a system
  colour (`Canvas`, `CanvasText`, `GrayText`, `Highlight`); a keyboard focus is a 2px ring in
  `focus`, 2px off the element, on everything that draws no focus look of its own (a text field
  keeps its own); and under `prefers-reduced-motion: reduce` animations and transitions end at
  once.

  Every scroll area inside the box has a thin bar, hidden at rest and drawn in the `scroll` token
  while the pointer is on that area or the focus is inside it. Each element carries its own rest
  colour rather than inheriting one, since `scrollbar-color` is inherited: a hovered wrapper (the
  page itself, whenever the pointer is anywhere in the editor) would otherwise pass the visible
  colour down to every pane inside it. The selectors sit in `:where()`, so a pane's own
  `[scrollbar-width:none]` still hides its bar.
  """
  def theme(assigns) do
    assigns = assign(assigns, :class, [@theme, theme_scheme(assigns.dark)])

    ~H"""
    <div data-role="pb-theme" class={@class}>{render_slot(@inner_block)}</div>
    """
  end

  defp theme_scheme(:tokens), do: "[[data-theme=dark]_&]:[color-scheme:dark]"
  defp theme_scheme(:filter), do: "[[data-theme=dark]_&]:[color-scheme:light]"

  @doc """
  The classes of a region inside a `:tokens` page that a plugin or another library draws with
  colours of its own (`data-pb-island` goes on the same element): in dark mode it keeps the light
  values and inverts itself, as the whole page did before the tokens, so its colours match the
  tokens' dark ones around it. A `position: fixed` element inside it is placed against the
  region in dark mode, since a filter holds its fixed children.

  A part that stays dark in both modes and sits inside such a region turns itself back with
  `[[data-theme=dark]_[data-pb-island]_&]:`.
  """
  @spec island() :: String.t()
  def island, do: @island

  @doc """
  The classes of a surface that stays dark in both modes (the code drawers): the scrollbars inside
  it take the `code-*` greys in place of the light surfaces' `scroll` tokens.
  """
  @spec code_scroll() :: String.t()
  def code_scroll, do: @code_scroll

  @doc """
  `island/0` for a part of the editor kind `kind` draws: its classes, or `nil` when the kind's
  `chrome` says `dark :tokens` (`MishkaCmsCore.Builder.Kind.Info.chrome_dark!/1`) and the part is
  its own, whose colours are all tokens and so follow dark mode with no filter. A part another
  extension adds to the kind keeps the island by passing `false` for `own?`.
  """
  @spec island(module(), boolean()) :: String.t() | nil
  def island(kind, own? \\ true), do: (island?(kind, own?) && @island) || nil

  @doc "Whether a region `island/2` answers for is an island: the value of its `data-pb-island`."
  @spec island?(module(), boolean()) :: boolean()
  def island?(kind, own? \\ true), do: not (own? and Info.chrome_dark!(kind) == :tokens)

  attr(:id, :string, default: "pb-topbar")
  slot(:inner_block, required: true)

  @doc """
  The 56px top bar. Its children are laid out in one row, 8px apart, in groups split by
  `divider/1` (12px of air on each side of the line); the one that should give way when the
  screen is narrow (`title_block/1`) carries `min-w-0 flex-1`, and every other one `flex-none`.

  It stays one row: the `PbFit` hook measures it, and while it does not fit (its buttons run past
  its edge, or the title block is narrower than 180px) the buttons with the highest `priority`
  leave it for the ••• menu, right to left (`overflow_bar/1` has the rule).
  """
  def top_bar(assigns) do
    ~H"""
    <header
      id={@id}
      phx-hook="PbFit"
      data-overflow
      data-identity-min="180"
      class="@container/topbar flex h-14 flex-none items-center gap-2 border-b border-(--pb-border-strong) bg-(--pb-chrome) px-4 max-[1060px]:gap-1.5 max-[1060px]:px-2.5"
    >
      {render_slot(@inner_block)}
    </header>
    """
  end

  @doc """
  What a bar does when it is too narrow for one row, for a bar that carries `phx-hook="PbFit"`
  and `data-overflow` (`top_bar/1`, an editor kind's toolbar).

  Each `bar_button/1` has a `priority`: 1 never leaves, 2 leaves after every 3. While the bar does
  not fit, the buttons leave one at a time, the highest priority first and, within one priority,
  the rightmost first, and each is drawn instead as its entry in the bar's ••• menu
  (`more_menu/1`'s `overflow`, with the same icon, label, pressed state and shortcut, doing the
  same thing). When the bar has room again they come back. A button leaves only when the menu
  holds its entry. LiveView cannot measure, so this is the hook's: it marks a button that left
  `data-overflowed` and shows its entry, and a patch keeps both (`JS.ignore_attributes/1`).

  The bar's rules, which a test holds every bar to: at most one primary (filled) action, and no
  more than 14 controls in the row.
  """
  @spec overflow_bar(map()) :: map()
  def overflow_bar(%{id: id, icon: icon, label: label, event: event} = item) do
    %{
      for: id,
      icon: icon,
      label: label,
      event: event,
      value: item[:value] || %{},
      checked: item[:active] == true,
      badge: item[:shortcut]
    }
  end

  attr(:link, :map, required: true, doc: "the attributes of the `<.link>`, such as `navigate`")
  attr(:title, :string, default: nil, doc: "where it goes, such as \"Back to Workflows\"")

  @doc "The back arrow at the start of the top bar: 32px, as every control of the bar."
  def back_link(assigns) do
    ~H"""
    <.link
      id="pb-back"
      {@link}
      class="grid size-8 flex-none place-items-center rounded-[9px] border border-(--pb-border) bg-(--pb-work) text-(--pb-text-3) hover:bg-(--pb-focus-soft) hover:text-(--pb-focus)"
      title={@title || gettext("Back")}
      aria-label={@title || gettext("Back")}
    >
      <Panels.icon name={:chevron} size={15} class="rotate-180" />
    </.link>
    """
  end

  attr(:dirty?, :boolean, default: false)
  attr(:title, :string, required: true, doc: "the saved state in words, read on hover")
  attr(:id, :string, default: nil, doc: "needed with `at`")
  attr(:at, :string, default: nil, doc: "the moment the title names, in ISO 8601")
  attr(:utc, :string, default: nil, doc: "that moment as the title says it, in UTC")

  @doc """
  The saved-state dot: amber while there are unsaved changes, green once they are saved. Given `at`,
  the time in its title is put in the reader's own clock (`PbLocalTime`).
  """
  def saved_state(assigns) do
    ~H"""
    <span
      id={@id}
      title={@title}
      phx-hook={@at && "PbLocalTime"}
      data-attr={@at && "title"}
      data-at={@at}
      data-utc={@utc}
      class={[
        "size-[5px] flex-none rounded-full",
        (@dirty? && "bg-(--pb-warning-solid)") || "bg-(--pb-success-solid)"
      ]}
    />
    """
  end

  attr(:id, :string, required: true)
  attr(:label, :string, required: true, doc: "the button's words, and its title unless `title`")
  attr(:icon, :atom, default: nil, doc: "a `MishkaCmsBuilderWeb.Live.Panels.icon/1` name")

  attr(:event, :any,
    required: true,
    doc: "the event a press pushes, with `value`, or a `Phoenix.LiveView.JS`"
  )

  attr(:value, :map, default: %{}, doc: "the map pushed with a string `event`")
  attr(:title, :string, default: nil, doc: "the hover title, when it says more than the label")
  attr(:active, :boolean, default: false, doc: "drawn pressed, in `tone`")
  attr(:tone, :atom, default: :violet, values: [:violet, :green], doc: "the pressed look")
  attr(:primary, :boolean, default: false, doc: "solid violet: the one main action of a bar")
  attr(:count, :integer, default: 0, doc: "a red count after the label; none at 0")
  attr(:disabled, :boolean, default: false)

  attr(:joined, :boolean,
    default: false,
    doc: "square the right edge: the left half of a split control"
  )

  attr(:fold, :atom,
    default: :bar,
    values: [:bar, :canvas, :never, :always],
    doc:
      "when the label gives way to the icon: `:bar` below a 1000px screen, `:canvas` while the canvas column is narrower than 720px, `:never` keeps it, `:always` draws a 32px square icon button whose label is its title"
  )

  attr(:priority, :integer,
    default: 1,
    values: [1, 2, 3],
    doc:
      "when it leaves a bar too narrow for it for the ••• menu: 1 never, 3 first (`overflow_bar/1`)"
  )

  attr(:class, :any, default: nil, doc: "more classes, such as when it hides on a narrow screen")
  attr(:rest, :global)

  @doc """
  One button of a top bar or a toolbar, the one recipe every editor's bar shares: 32px high,
  radius 9, 12px words at weight 600 and a 15px icon. A pressed one (`active`) takes the violet
  or, for a running preview, the green look. The label folds to the icon by `fold`, with the
  words kept as its title and `aria-label`; `fold: :always` is the icon button of the bar, such
  as History.
  """
  def bar_button(assigns) do
    ~H"""
    <button
      id={@id}
      type="button"
      phx-click={bar_click(@event, @value)}
      title={@title || @label}
      aria-label={@label}
      aria-pressed={@active && "true"}
      disabled={@disabled}
      data-bar-action
      data-primary={@primary && "true"}
      data-priority={@priority > 1 && @priority}
      phx-mounted={@priority > 1 && JS.ignore_attributes(["data-overflowed"])}
      class={[
        "inline-flex h-8 flex-none items-center gap-1.5 border text-[12px] font-semibold disabled:cursor-not-allowed disabled:opacity-50 data-overflowed:hidden",
        bar_shape(@fold, @icon),
        (@joined && "rounded-l-[9px] border-r-0") || "rounded-[9px]",
        bar_look(@primary, @active, @tone),
        @class
      ]}
      {@rest}
    >
      <Panels.icon :if={@icon} name={@icon} size={15} class="flex-none" />
      <span data-role="pb-lbl" class={bar_fold(@fold, @icon)}>{@label}</span>
      <span
        :if={@count > 0}
        id={"#{@id}-count"}
        class="flex h-4 min-w-4 items-center justify-center rounded-[9px] bg-(--pb-danger-count) px-1 text-[10px] font-bold text-(--pb-on-signal)"
      >
        {@count}
      </span>
    </button>
    """
  end

  defp bar_click(event, value) when is_binary(event), do: JS.push(event, value: value)
  defp bar_click(%JS{} = js, _value), do: js

  defp bar_look(true, _active, _tone),
    do: "border-(--pb-focus) bg-(--pb-focus) text-(--pb-on-signal) hover:bg-(--pb-focus-strong)"

  defp bar_look(false, true, tone), do: bar_active(tone)

  defp bar_look(false, false, _tone),
    do:
      "border-(--pb-border) bg-(--pb-chrome) text-(--pb-text-3) hover:bg-(--pb-focus-soft) hover:text-(--pb-focus)"

  defp bar_active(:green),
    do: "border-(--pb-success-line) bg-(--pb-success-soft) text-(--pb-success)"

  defp bar_active(_violet), do: "border-(--pb-focus-line) bg-(--pb-focus-soft) text-(--pb-focus)"

  defp bar_shape(:always, icon) when not is_nil(icon), do: "w-8 justify-center px-0"
  defp bar_shape(:bar, icon) when not is_nil(icon), do: "px-3 max-[1000px]:px-2"
  defp bar_shape(_fold, _icon), do: "px-3"

  defp bar_fold(_fold, nil), do: nil
  defp bar_fold(:always, _icon), do: "sr-only"
  defp bar_fold(:bar, _icon), do: "max-[1000px]:sr-only"
  defp bar_fold(:canvas, _icon), do: "@max-[720px]/canvas:sr-only"
  defp bar_fold(:never, _icon), do: nil

  attr(:class, :any, default: nil)

  @doc """
  The 1px by 20px line between two groups of a bar: with the bar's 8px gap, 12px of air on each
  side.
  """
  def divider(assigns) do
    ~H"""
    <span
      aria-hidden="true"
      data-role="pb-divider"
      class={["mx-1 h-5 w-px flex-none bg-(--pb-border-strong)", @class]}
    />
    """
  end

  attr(:id, :string, required: true)
  attr(:label, :string, required: true)
  attr(:title, :string, default: nil, doc: "read on hover")

  attr(:at, :any,
    default: nil,
    doc: "the moment the label says with `Panels.ago/1`, put in the reader's own clock"
  )

  attr(:tone, :atom,
    default: :neutral,
    values: [:neutral, :info, :ok, :warning, :error],
    doc:
      "the tint: `:info` is the violet of a draft and a version, `:ok`, `:warning` and `:error` the green, amber and red of a state"
  )

  attr(:event, :any, default: nil, doc: "a press pushes it with `value`; a plain chip without")
  attr(:value, :map, default: %{})
  attr(:icon, :atom, default: nil, doc: "an icon before the words")
  attr(:dot, :boolean, default: false, doc: "a dot in the tone's colour before the words")
  attr(:caret, :boolean, default: false, doc: "a caret after the words: the press opens a menu")
  attr(:class, :any, default: nil)
  attr(:rest, :global)

  @doc """
  A small pill on a title block's status line or beside its title: the version ("v4 draft · v3
  live"), a level ("L1 · asks every time"), the count of what to fix ("● 4 to fix"), a scope
  ("site-b"). With an `event` it is a button, else a plain label.
  """
  def status_chip(%{event: nil} = assigns) do
    ~H"""
    <span id={@id} title={@title} class={[chip_class(@tone), @class]} {@rest}>
      <.chip_face id={@id} at={@at} label={@label} tone={@tone} icon={@icon} dot={@dot} caret={false} />
    </span>
    """
  end

  def status_chip(assigns) do
    ~H"""
    <button
      id={@id}
      type="button"
      phx-click={bar_click(@event, @value)}
      title={@title || @label}
      class={[chip_class(@tone), "hover:brightness-[.97]", @class]}
      {@rest}
    >
      <.chip_face
        id={@id}
        at={@at}
        label={@label}
        tone={@tone}
        icon={@icon}
        dot={@dot}
        caret={@caret}
      />
    </button>
    """
  end

  attr(:id, :string, required: true)
  attr(:at, :any, required: true)
  attr(:label, :string, required: true)
  attr(:tone, :atom, required: true)
  attr(:icon, :atom, default: nil)
  attr(:dot, :boolean, default: false)
  attr(:caret, :boolean, default: false)

  defp chip_face(assigns) do
    ~H"""
    <span :if={@dot} class={["size-[6px] flex-none rounded-full", chip_dot(@tone)]} />
    <Panels.icon :if={@icon} name={@icon} size={10} class="flex-none" />
    <span id={@at && "#{@id}-words"} class="truncate" {Panels.own_clock(@at)}>{@label}</span>
    <Panels.icon :if={@caret} name={:chevron} size={9} class="flex-none rotate-90" />
    """
  end

  defp chip_class(tone),
    do: [
      "inline-flex h-5 min-w-0 max-w-[220px] items-center gap-1 truncate rounded-full border px-2 font-['Space_Grotesk'] text-[10.5px] font-bold leading-none",
      chip_tone(tone)
    ]

  defp chip_tone(:info), do: "border-(--pb-focus-line) bg-(--pb-focus-soft) text-(--pb-focus)"
  defp chip_tone(:ok), do: "border-(--pb-success-line) bg-(--pb-success-soft) text-(--pb-success)"

  defp chip_tone(:warning),
    do: "border-(--pb-warning-line) bg-(--pb-warning-soft) text-(--pb-warning)"

  defp chip_tone(:error), do: "border-(--pb-danger-line) bg-(--pb-danger-soft) text-(--pb-danger)"
  defp chip_tone(_neutral), do: "border-(--pb-border) bg-(--pb-fill) text-(--pb-text-3)"

  defp chip_dot(:info), do: "bg-(--pb-focus)"
  defp chip_dot(:ok), do: "bg-(--pb-success-solid)"
  defp chip_dot(:warning), do: "bg-(--pb-warning-solid)"
  defp chip_dot(:error), do: "bg-(--pb-danger-solid)"
  defp chip_dot(_neutral), do: "bg-(--pb-text-muted-3)"

  attr(:id, :string, default: "pb-title-block")
  attr(:title, :string, required: true, doc: "the document's name")
  attr(:title_id, :string, default: nil, doc: "the title's id; `<id>-title` when `nil`")

  attr(:title_event, :any,
    default: nil,
    doc:
      "a press on the title pushes it with `title_value`, and a pencil shows on hover; plain text without"
  )

  attr(:title_value, :map, default: %{})
  attr(:title_hint, :string, default: nil, doc: "the title's hover words, such as \"Rename\"")

  slot(:lead, doc: "before the title on its line: the muted crumb link, such as \"Workflows ›\"")
  slot(:chips, doc: "after the title on its line: the scope chips")
  slot(:status, doc: "the second line: the saved dot and words, then the status chips")

  @doc """
  The title block at the start of a top bar, the one shape both editors share: line 1 is the
  crumb `lead`, the title (15px Space Grotesk, a button when `title_event` is set) and its
  `chips`; line 2 is the `status` line. It is the child of the bar that gives way: it takes what
  is left and truncates, so the controls on its right stay whole.
  """
  def title_block(assigns) do
    ~H"""
    <div id={@id} data-role="pb-identity" class="flex min-w-0 flex-1 flex-col justify-center">
      <div class="flex min-w-0 items-center gap-1.5">
        {render_slot(@lead)}
        <button
          :if={@title_event}
          type="button"
          id={@title_id || "#{@id}-title"}
          phx-click={bar_click(@title_event, @title_value)}
          title={@title_hint || @title}
          class="group inline-flex min-w-0 items-center gap-1 rounded-[6px] font-['Manrope'] text-[15px] font-extrabold leading-tight text-(--pb-ink) hover:text-(--pb-focus) focus-visible:text-(--pb-focus)"
        >
          <span class="truncate">{@title}</span>
          <Panels.icon
            name={:edit}
            size={12}
            class="flex-none opacity-0 group-hover:opacity-70 group-focus-visible:opacity-70"
          />
        </button>
        <h1
          :if={is_nil(@title_event)}
          id={@title_id || "#{@id}-title"}
          class="truncate font-['Manrope'] text-[15px] font-extrabold leading-tight text-(--pb-ink)"
        >
          {@title}
        </h1>
        {render_slot(@chips)}
      </div>
      <div
        :if={@status != []}
        class="mt-0.5 flex min-w-0 items-center gap-1.5 text-[11px] font-medium text-(--pb-text-muted)"
      >
        {render_slot(@status)}
      </div>
    </div>
    """
  end

  attr(:id, :string, default: "pb-zoom")
  attr(:kind, :string, default: "single", doc: "the zoom `PbZoom` paints, as its `data-zoom`")
  attr(:zoom, :integer, required: true, doc: "the zoom the server holds, in percent")
  attr(:min, :integer, required: true)
  attr(:max, :integer, required: true)
  attr(:event, :string, required: true, doc: "the event `PbZoom` pushes once the clicks stop")

  @doc """
  The zoom row: out, the percent (which resets to 100%), in.

  Stepped in the browser by the `PbZoom` hook, which clamps every click to `min`..`max` and tells
  the server through `event` once the clicks stop; the server clamps what it is told with the same
  pair.
  """
  def zoom_control(assigns) do
    ~H"""
    <div
      id={@id}
      phx-hook="PbZoom"
      data-zoom={@kind}
      {%{"data-#{@kind}-zoom" => @zoom}}
      data-min={@min}
      data-max={@max}
      data-event={@event}
      class="flex items-center gap-1.5 px-2 py-2"
    >
      <span class="flex-1 text-[10.5px] font-bold uppercase tracking-[0.08em] text-(--pb-text-muted)">
        {gettext("Zoom")}
      </span>
      <button
        type="button"
        id={"#{@id}-out"}
        data-zoom-step="-10"
        title={gettext("Zoom out")}
        disabled={@zoom <= @min}
        class="grid size-[26px] place-items-center rounded-[7px] border border-(--pb-border) bg-(--pb-float) text-(--pb-text-3) hover:bg-(--pb-hover) disabled:cursor-not-allowed disabled:text-(--pb-text-disabled)"
      >
        <Panels.icon name={:minus} size={13} />
      </button>
      <button
        type="button"
        id={"#{@id}-reset"}
        data-zoom-reset="100"
        class="h-[26px] min-w-12 rounded-[7px] border border-(--pb-border) bg-(--pb-subtle) font-['Space_Grotesk'] text-[11px] font-bold text-(--pb-text-2) hover:bg-(--pb-fill)"
      >
        <span data-zoom-label={@kind}>{@zoom}%</span>
      </button>
      <button
        type="button"
        id={"#{@id}-in"}
        data-zoom-step="10"
        title={gettext("Zoom in")}
        disabled={@zoom >= @max}
        class="grid size-[26px] place-items-center rounded-[7px] border border-(--pb-border) bg-(--pb-float) text-(--pb-text-3) hover:bg-(--pb-hover) disabled:cursor-not-allowed disabled:text-(--pb-text-disabled)"
      >
        <Panels.icon name={:plus} size={13} />
      </button>
    </div>
    """
  end

  attr(:current_user, :any, default: nil)

  attr(:editors, :list,
    default: [],
    doc: "everybody else with the document open, people and agents, from `Presence`"
  )

  attr(:working, :map,
    default: %{},
    doc: "the agents changing the document now, by id (`MishkaCmsBuilderWeb.Live.PageAgents`)"
  )

  @doc """
  Who is in this session: you first, then up to two others and a "+N", each disc in its person's
  own colour and named on hover. Below 1180px the stack gives way to one chip that counts everybody.
  An agent that is changing the document now wears a soft ring that pulses (`data-working`),
  stilled by `prefers-reduced-motion`.
  """
  def avatars(assigns) do
    ~H"""
    <div
      data-role="pb-avatars"
      id="pb-avatars"
      role="group"
      aria-label={avatars_title(@editors)}
      title={avatars_title(@editors)}
      class="ml-1 flex flex-none items-center max-[1180px]:hidden"
    >
      <%!-- An agent's chip is a rounded square, a person's a circle: "Claude Code, as Sam" is not
            a colleague, and the stack says so before the name is read. --%>
      <span
        :for={chip <- avatars(@current_user, @editors, @working)}
        role="img"
        aria-label={chip.name}
        title={chip.name}
        data-agent={chip.agent? && "true"}
        data-working={chip.working? && "true"}
        class={[
          "grid size-[26px] place-items-center border-2 border-(--pb-chrome) font-['Space_Grotesk'] text-[10px] font-bold [&:not(:first-child)]:-ml-2",
          (chip.agent? && "rounded-[8px]") || "rounded-full",
          chip.working? &&
            "relative outline-2 outline-offset-1 outline-(--pb-success-solid) motion-safe:animate-pulse",
          chip.tone
        ]}
      >
        {chip.initials}
      </span>
    </div>
    <%!-- NARROWER THAN THE STACK HAS ROOM FOR, the bar still says somebody else is here. Below
          1180px the stack goes, with the invitation beside it, and a colleague editing the same page
          — the one case where an edit can overwrite theirs — would vanish from the screen. One chip
          counts everybody, you included, and names them on hover; editing alone, there is nothing to
          say and it is not drawn. At a phone's width (560px and under) the bar is already wider
          than the screen and its right end is cut off, so the chip would only push more of it out of
          sight; it stays out. --%>
    <span
      :if={@editors != []}
      id="pb-editors-count"
      data-role="pb-editors-count"
      role="img"
      aria-label={avatars_title(@editors) <> ": " <> editor_names(@current_user, @editors)}
      title={editor_names(@current_user, @editors)}
      class="hidden h-[26px] flex-none items-center gap-1 rounded-full bg-(--pb-focus-soft) px-2 font-['Space_Grotesk'] text-[11px] font-bold text-(--pb-focus) max-[1180px]:flex max-[560px]:hidden"
    >
      <Panels.icon name={:people} size={13} class="flex-none" />{length(@editors) + 1}
    </span>
    """
  end

  attr(:id, :string, required: true)
  attr(:panel, :string, required: true, doc: "the panel `PbGrip` resizes, as its `data-panel`")
  attr(:min, :integer, required: true)
  attr(:max, :integer, required: true)
  attr(:var, :string, required: true, doc: "the CSS custom property the drag writes to")
  attr(:class, :string, default: nil)

  attr(:target, :string,
    default: nil,
    doc: "the id of the panel it sizes, when it is not the page editor's `left` or `right`"
  )

  attr(:side, :atom,
    values: [nil, :left, :right],
    default: nil,
    doc: "the screen edge the panel sits on, when `panel` does not say it"
  )

  attr(:value, :integer,
    default: nil,
    doc: "the panel's stored width, read out to a screen reader"
  )

  @doc """
  The 6px drag handle between a panel and the canvas.

  The `PbGrip` hook writes the width to `var` on `<html>` while dragging, stops at `min`/`max`,
  and tells the server the final size (`resize` `{panel, value}`); the panel renders the stored
  size as the fallback of the same variable, so a render mid-drag never snaps it back. The grip is
  a focusable separator: the arrow keys move it 16px (64px with Shift), Home and End to `min` and
  `max`. Under a finger (a coarse pointer) it takes presses 14px further on every side
  (`grip_reach/0`), while it looks the same.
  """
  def grip(assigns) do
    assigns = assign(assigns, :grip_reach, @grip_reach)

    ~H"""
    <div
      data-role="pb-grip"
      id={@id}
      phx-hook="PbGrip"
      data-panel={@panel}
      data-min={@min}
      data-max={@max}
      data-var={@var}
      data-target={@target}
      data-side={@side}
      role="separator"
      tabindex="0"
      aria-orientation="vertical"
      aria-label={gettext("Resize the panel")}
      aria-valuemin={@min}
      aria-valuemax={@max}
      aria-valuenow={@value}
      title={gettext("Drag to resize")}
      class={[
        "w-1.5 flex-none cursor-col-resize focus-visible:bg-(--pb-focus-line-4) focus-visible:outline-none",
        @grip_reach,
        @class,
        "hover:bg-(--pb-focus-hover) max-[900px]:hidden"
      ]}
    />
    """
  end

  attr(:id, :string,
    required: true,
    doc: "the panel's id; its rail, tabs and grip are named after it"
  )

  attr(:panel, :string, required: true, doc: "the `PbGrip` panel name")
  attr(:hidden, :boolean, default: false, doc: "collapsed into the narrow rail")
  attr(:width, :integer, required: true, doc: "the stored width in pixels")
  attr(:var, :string, required: true)
  attr(:min, :integer, required: true)
  attr(:max, :integer, required: true)
  attr(:tabs, :list, required: true, doc: "`{key, label, icon}` for each tab")
  attr(:tab, :any, required: true, doc: "the key of the open tab")
  attr(:tab_event, :string, required: true, doc: "pushed with `tab` when a tab is pressed")

  attr(:marked, :list,
    default: [],
    doc: "keys whose tab carries a violet dot, such as an Inspector with something new to show"
  )

  attr(:toggle_event, :string, required: true, doc: "collapses and opens the panel")
  attr(:rail_label, :string, required: true, doc: "the word on the collapsed rail")
  attr(:rail_title, :string, required: true)

  attr(:class, :any,
    default: nil,
    doc: "extra classes on the panel, such as its phone visibility"
  )

  slot(:inner_block, required: true, doc: "the open tab's content")

  @doc """
  The left side panel: a tab strip with a collapse chevron on the outside edge, the open tab's
  content, and a grip on the canvas side. Collapsed, it is a 34px rail that opens it again. A key
  in `marked` carries a violet dot on its tab (`#<id>tab-<key>-mark`).

  The rail and the panel swap inside one wrapper that is always in the DOM, so the number of nodes
  before the canvas never changes. When it did, every sibling after them shifted position, LiveView
  rebuilt the centre column, and the canvas iframe was re-created and reloaded on every collapse.
  `display:contents` keeps the flex layout exactly as it was.
  """
  def side_panel(assigns) do
    ~H"""
    <div class="contents">
      <.collapsed_rail
        :if={@hidden}
        id={"#{@id}-rail"}
        side={:left}
        click={@toggle_event}
        label={@rail_label}
        title={@rail_title}
      />

      <aside
        :if={!@hidden}
        data-role={@id}
        id={@id}
        style={"width:var(#{@var}, #{@width}px)"}
        class={[
          "flex flex-none flex-col border-r border-(--pb-border-strong) bg-(--pb-toolbox)",
          @class
        ]}
      >
        <div class="flex flex-none items-center gap-1 px-3.5 pt-3">
          <div
            data-role={"#{@id}tabs"}
            class="flex min-w-0 flex-1 gap-0.5 rounded-[10px] bg-(--pb-fill) p-[3px]"
          >
            <%!-- The label carries `truncate`, not the button. `truncate` on a flex CONTAINER does
                  nothing: the bare text is an anonymous flex item that refuses to shrink past its
                  own width, so the row overflowed and `justify-center` split the overflow evenly —
                  clipping the FIRST tab's glyph against the panel edge. Shrinking the label instead
                  keeps every glyph whole at any width the drag handle can reach. --%>
            <button
              :for={{key, label, icon} <- @tabs}
              type="button"
              id={"#{@id}tab-#{key}"}
              phx-click={@tab_event}
              phx-value-tab={key}
              title={label}
              class={[
                "relative flex h-[30px] min-w-0 flex-1 items-center justify-center gap-1 overflow-hidden rounded-[8px] px-1 text-[10.5px] font-bold",
                (@tab == key &&
                   "bg-(--pb-float) text-(--pb-focus) shadow-[0_1px_3px_rgba(30,28,24,.12)]") ||
                  "text-(--pb-text-muted)"
              ]}
            >
              <Panels.icon name={icon} size={12} class="flex-none" />
              <span class="min-w-0 truncate">{label}</span>
              <span
                :if={to_string(key) in Enum.map(@marked, &to_string/1)}
                id={"#{@id}tab-#{key}-mark"}
                aria-hidden="true"
                class="absolute right-1 top-1 size-1.5 rounded-full bg-(--pb-focus-dot)"
              />
            </button>
          </div>
          <button
            type="button"
            phx-click={@toggle_event}
            title={gettext("Collapse panel")}
            class="grid h-[30px] w-5 flex-none place-items-center text-(--pb-text-faint) hover:text-(--pb-focus)"
          >
            <Panels.icon name={:chevron} size={13} class="rotate-180" />
          </button>
        </div>

        {render_slot(@inner_block)}
      </aside>

      <.grip
        :if={!@hidden}
        id={"pb-grip-#{@panel}"}
        panel={@panel}
        min={@min}
        max={@max}
        var={@var}
        class="bg-transparent"
      />
    </div>
    """
  end

  attr(:id, :string, required: true, doc: "the rail's id; its collapsed strip is named after it")
  attr(:panel, :string, required: true, doc: "the `PbGrip` panel name")
  attr(:hidden, :boolean, default: false, doc: "collapsed into the narrow strip")
  attr(:width, :integer, required: true, doc: "the stored width in pixels")
  attr(:var, :string, required: true)
  attr(:min, :integer, required: true)
  attr(:max, :integer, required: true)

  attr(:tabs, :list,
    required: true,
    doc:
      "`%{key, label, icon}` for each tab, `key` a string, `icon` an icon name or `nil`; a `count` draws a badge"
  )

  attr(:tab, :string, required: true, doc: "the key of the open tab")
  attr(:tab_event, :string, required: true, doc: "pushed with `tab` when a tab is pressed")

  attr(:toggle_event, :any,
    required: true,
    doc: "collapses and opens the rail: an event name or a `Phoenix.LiveView.JS`"
  )

  attr(:rail_label, :string, required: true, doc: "the word on the collapsed strip")
  attr(:rail_title, :string, required: true)
  attr(:class, :any, default: nil, doc: "extra classes on the rail, such as its phone visibility")
  slot(:inner_block, required: true, doc: "the open tab's content")

  @doc """
  The right rail: a grip on the canvas side, then the tab strip with the collapse chevron on the
  outside edge — mirrored from `side_panel/1`, so both fold away from the canvas rather than toward
  it — and the open tab's content. Collapsed, it is a 34px strip that opens it again.

  A tab is drawn with its icon when it names one, and with its label alone when it does not. A
  label is never cut: the server works out from the labels' lengths whether they all fit the
  rail's width (`data-fit="labels"`), and when they do not the strip shows the icons alone
  (`data-fit="icons"`), each tab named by its title, as the page's left panel does.
  """
  def rail(assigns) do
    assigns = assign(assigns, :fit, strip_fit(assigns.tabs, assigns.width))

    ~H"""
    <.grip
      :if={!@hidden}
      id={"pb-grip-#{@panel}"}
      panel={@panel}
      min={@min}
      max={@max}
      var={@var}
      target={@id}
      side={:right}
      value={@width}
    />

    <aside
      :if={!@hidden}
      data-role={@id}
      id={@id}
      style={"width:var(#{@var}, #{@width}px)"}
      class={[
        "flex flex-none flex-col border-l border-(--pb-border-strong) bg-(--pb-inspector)",
        @class
      ]}
    >
      <div class="flex flex-none items-center gap-1 px-3.5 pt-3">
        <button
          type="button"
          phx-click={@toggle_event}
          title={gettext("Collapse panel")}
          class="grid h-[30px] w-5 flex-none place-items-center text-(--pb-text-faint) hover:text-(--pb-focus)"
        >
          <Panels.icon name={:chevron} size={13} />
        </button>
        <.tab_strip
          id={"#{@id}-tabs"}
          tabs={@tabs}
          tab={@tab}
          tab_event={@tab_event}
          fit={@fit}
          button_id="pb-rail-"
        />
      </div>

      {render_slot(@inner_block)}
    </aside>

    <.collapsed_rail
      :if={@hidden}
      id={"#{@id}-rail"}
      side={:right}
      click={@toggle_event}
      label={@rail_label}
      title={@rail_title}
    />
    """
  end

  attr(:id, :string, required: true)
  attr(:tabs, :list, required: true, doc: "`%{key, label, icon}`, as `rail/1` takes them")
  attr(:tab, :string, required: true, doc: "the key of the open tab")
  attr(:tab_event, :string, required: true, doc: "pushed with `tab` when a tab is pressed")
  attr(:fit, :atom, values: [:labels, :icons], default: :labels)
  attr(:button_id, :string, required: true, doc: "the start of each tab's id, its key after it")

  @doc """
  A strip of tabs in a grey pill, the open one white: the right rail's, and a kind's left panel's.
  With `data-fit="labels"` each tab shows its icon and its label at their own width, the spare
  room shared out; with `data-fit="icons"` each shows its icon alone and names itself in its title
  (a tab without an icon keeps its label). A `count` on a tab draws a small badge, such as the
  problems on Checks.

  `fit` is the server's first guess, from the labels' lengths. The `PbFit` hook then measures the
  strip itself: on mount, whenever its own box changes size (a `ResizeObserver`) and after each
  patch, it tries the labels and keeps them only when nothing overflows. The attribute is the
  browser's from then on (`JS.ignore_attributes/1`), so a patch, such as a sheet closing, never
  puts back a stale guess. The look follows the attribute alone (`group-data-[fit=…]`).
  """
  def tab_strip(assigns) do
    ~H"""
    <div
      id={@id}
      role="tablist"
      data-fit={@fit}
      phx-hook="PbFit"
      phx-mounted={JS.ignore_attributes(["data-fit"])}
      class="group/strip flex min-w-0 flex-1 gap-0.5 overflow-hidden rounded-[10px] bg-(--pb-fill) p-[3px]"
    >
      <button
        :for={tab <- @tabs}
        type="button"
        role="tab"
        id={@button_id <> to_string(tab.key)}
        data-testid={"rail-tab-#{tab.key}"}
        phx-click={@tab_event}
        phx-value-tab={tab.key}
        title={tab.label}
        aria-selected={to_string(@tab == tab.key)}
        class={[
          "relative flex h-[30px] min-w-0 flex-1 items-center justify-center gap-1.5 whitespace-nowrap rounded-[8px] px-1 text-[10.5px] font-bold group-data-[fit=labels]/strip:min-w-fit group-data-[fit=labels]/strip:basis-0 group-data-[fit=labels]/strip:px-2",
          (@tab == tab.key &&
             "bg-(--pb-float) text-(--pb-focus) shadow-[0_1px_3px_rgba(30,28,24,.12)]") ||
            "text-(--pb-text-muted) hover:text-(--pb-focus)"
        ]}
      >
        <Panels.icon :if={tab[:icon]} name={tab.icon} size={13} class="flex-none" />
        <span class={tab[:icon] && "group-data-[fit=icons]/strip:sr-only"}>{tab.label}</span>
        <span
          :if={(tab[:count] || 0) > 0}
          data-testid={"rail-tab-count-#{tab.key}"}
          class={[
            "inline-flex h-[15px] min-w-[15px] flex-none items-center justify-center rounded-full bg-(--pb-danger-solid) px-[4px] font-['Space_Grotesk'] text-[9px] font-bold leading-none text-(--pb-on-signal)",
            "group-data-[fit=icons]/strip:absolute group-data-[fit=icons]/strip:right-0 group-data-[fit=icons]/strip:top-0"
          ]}
        >
          {tab.count}
        </span>
      </button>
    </div>
    """
  end

  @letter 6.3
  @tab_padding 16
  @icon_room 19.5
  @badge_room 21
  @strip_chrome 28 + 20 + 4 + 6 + 8

  @doc """
  The server's first guess for a tab strip of `width` pixels: `:labels` when the labels fit,
  `:icons` otherwise (`tab_strip/1`'s `PbFit` then measures the strip itself). The strip's font
  (10.5px bold) is about 6.3px a letter; each tab adds its padding, its icon and gap, and its
  badge. The room is the width less the rail's padding, the collapse button, the pill's padding
  and gaps, and 8px so a label is never drawn against the pill's edge.
  """
  @spec strip_fit([map()], number()) :: :labels | :icons
  def strip_fit(tabs, width) do
    needed =
      tabs
      |> Enum.map(&tab_width/1)
      |> Enum.sum()

    room = width - @strip_chrome - 2 * max(length(tabs) - 1, 0)

    (needed <= room && :labels) || :icons
  end

  defp tab_width(tab) do
    String.length(tab.label || "") * @letter + @tab_padding +
      ((tab[:icon] && @icon_room) || 0) + (((tab[:count] || 0) > 0 && @badge_room) || 0)
  end

  attr(:id, :string, required: true)

  attr(:side, :atom,
    values: [:left, :right],
    required: true,
    doc: "the edge of the screen it is on"
  )

  attr(:click, :any, required: true, doc: "the event or `Phoenix.LiveView.JS` a press runs")
  attr(:label, :string, required: true, doc: "the word set down the strip")
  attr(:title, :string, required: true)

  attr(:class, :string,
    default: "flex max-[900px]:hidden",
    doc: "its display at each width: by default only above 900px"
  )

  @doc """
  The 34px strip a collapsed panel or rail leaves on its edge: a chevron pointing toward the
  canvas and the panel's name set vertically, one press from opening it again.
  """
  def collapsed_rail(assigns) do
    ~H"""
    <button
      type="button"
      phx-click={@click}
      id={@id}
      title={@title}
      class={[
        "w-[34px] flex-none flex-col items-center gap-3 bg-(--pb-toolbox) py-3 hover:bg-(--pb-subtle)",
        (@side == :left && "border-r border-(--pb-border-strong)") ||
          "border-l border-(--pb-border-strong)",
        @class
      ]}
    >
      <Panels.icon
        name={:chevron}
        size={15}
        class={(@side == :right && "rotate-180 text-(--pb-focus)") || "text-(--pb-focus)"}
      />
      <span class="text-[10px] font-bold uppercase tracking-[0.13em] text-(--pb-text-muted) [writing-mode:vertical-rl]">
        {@label}
      </span>
    </button>
    """
  end

  @field Enum.map_join(
           ~w(input select textarea [contenteditable]),
           ", ",
           &"#{&1}:not([phx-change=filter] *):not([phx-change=change_page_size] *)"
         )

  @doc """
  What a press beside a window or a sheet does, for its `phx-click-away`: it closes `box` through
  the box's own `data-close`, unless the box holds a field, whose typed text would be lost without
  a word, and a button of its own that pushes `event`. A table's own filter and page size are not
  such fields. The box is asked as it stands at the press, so a sheet answers for the tab it shows.
  """
  @spec close_outside(String.t(), String.t()) :: JS.t()
  def close_outside(box, event),
    do: JS.exec("data-close", to: "#{box}:not(:has(#{@field}):has([phx-click*=#{event}]))")

  attr(:id, :string, required: true)

  attr(:click, :any,
    required: true,
    doc: "the event or `Phoenix.LiveView.JS` that closes the drawer"
  )

  attr(:class, :any, default: nil, doc: "when it shows: a narrow width and an open drawer")

  @doc """
  The shade behind a side panel opened as a drawer on a narrow screen: it dims the canvas, and a
  press on it closes the drawer. Its parent places it (`relative`); the drawer sits above it.
  Hidden unless `class` shows it, so a wide screen never draws it.
  """
  def drawer_backdrop(assigns) do
    ~H"""
    <div
      id={@id}
      data-role="pb-drawer-backdrop"
      aria-hidden="true"
      phx-click={@click}
      class={["absolute inset-0 z-20 hidden bg-(--pb-scrim)/[.42]", @class]}
    />
    """
  end

  @doc """
  The classes that make a dialog take the whole screen below 680px: `:box` on a dialog as tall as
  the screen that scrolls inside, `:page` on one that grows with its content while the shade
  around it scrolls, and `:shade` on the dimmed layer around either, which then keeps no margin.
  """
  @spec full_bleed(:box | :page | :shade) :: String.t()
  def full_bleed(:box), do: "max-[680px]:h-full " <> @full_bleed
  def full_bleed(:page), do: "max-[680px]:min-h-full " <> @full_bleed
  def full_bleed(:shade), do: "max-[680px]:p-0"

  @doc "A drawer's width on a narrow screen, over its own stored width."
  @spec drawer_width() :: String.t()
  def drawer_width, do: "max-[900px]:!w-[min(312px,88%)]"

  attr(:flash, :map, required: true)

  attr(:undo, :any,
    default: nil,
    doc: "`{kind, message}`: the toast saying exactly that offers Undo"
  )

  attr(:action, :any,
    default: nil,
    doc:
      "`{kind, message, label}`: the toast saying exactly that offers a button with `label`, which pushes `toast_action`"
  )

  attr(:class, :any, default: nil, doc: "where the stack sits, such as the bottom of the canvas")

  @doc """
  The page's notices, one dark strip (`toast`) for each kind said, stacked and centred. A strip
  rises and fades in over 0.16s (at once under reduced motion), names its signal with an icon in
  that signal's colour, and leaves by itself through the host's `FlashAutoDismiss` hook: a
  confirmation or an info after 5 seconds, a warning, an error or any toast that offers Undo after
  8, the clock held while the pointer is on it. The stack takes no presses, so nothing under it is blocked; only its buttons
  do: the close, and Undo on the toast `undo` names, which steps back the change it reports
  exactly as ⌘Z does (`pb:step` on `#pb-root`, which `PbShortcuts` pushes) and closes the toast,
  and the button the toast `action` names (`toast_action`, which the page answers, such as
  opening the settings of what the change made), which closes it too.

  The wrapper is always drawn, empty or not, so a notice coming or going never moves what is
  around it (the page editor's canvas is an iframe, which a move reloads). The ids are the core's
  flash group's (`#mishka-flash`, `#flash-<kind>`).
  """
  def toasts(assigns) do
    assigns = assign(assigns, kinds: @toasts, toast_in: @toast_in, undo_after: @undo_after)

    ~H"""
    <div
      id="mishka-flash"
      data-role="pb-toasts"
      class={["pointer-events-none flex flex-col items-center gap-2", @class]}
    >
      <div
        :for={{kind, toast} <- @kinds}
        :if={message = Phoenix.Flash.get(@flash, kind)}
        id={"flash-#{kind}"}
        phx-hook="FlashAutoDismiss"
        data-kind={kind}
        data-dismiss-after={
          ((@undo == {kind, message} or match?({^kind, ^message, _label}, @action)) && @undo_after) ||
            toast.after
        }
        phx-mounted={JS.transition(@toast_in, time: 160)}
        role={(kind in [:warning, :error] && "alert") || "status"}
        aria-live={(kind in [:warning, :error] && "assertive") || "polite"}
        class="flex max-w-full items-center gap-2.5 rounded-[12px] bg-(--pb-toast) py-1.5 pl-3 pr-1.5 text-[12.5px] font-semibold leading-[1.45] text-white shadow-[0_14px_40px_rgba(20,18,26,.28)]"
      >
        <CoreComponents.icon name={toast.icon} class={"size-4 flex-none " <> toast.tone} />
        <span class="min-w-0 flex-1 py-1">{message}</span>
        <button
          :if={@undo == {kind, message}}
          type="button"
          id={"flash-#{kind}-undo"}
          phx-click={
            JS.dispatch("pb:step", to: "#pb-root", detail: %{step: "undo"})
            |> toast_close(kind)
          }
          class="pointer-events-auto h-7 flex-none rounded-[8px] bg-(--pb-toast-action) px-3 text-[11.5px] font-bold text-(--pb-code) hover:bg-(--pb-toast-action-hover)"
        >
          {gettext("Undo")}
        </button>
        <button
          :if={match?({^kind, ^message, _label}, @action)}
          type="button"
          id={"flash-#{kind}-action"}
          phx-click={JS.push("toast_action") |> toast_close(kind)}
          class="pointer-events-auto h-7 flex-none rounded-[8px] bg-(--pb-toast-action) px-3 text-[11.5px] font-bold text-(--pb-code) hover:bg-(--pb-toast-action-hover)"
        >
          {elem(@action, 2)}
        </button>
        <button
          type="button"
          id={"flash-#{kind}-close"}
          phx-click={toast_close(kind)}
          title={gettext("Close")}
          aria-label={gettext("Close")}
          class="pointer-events-auto grid size-7 flex-none place-items-center rounded-[8px] text-(--pb-code-text-muted) hover:bg-(--pb-code-raised) hover:text-white"
        >
          <CoreComponents.icon name="hero-x-mark" class="size-4" />
        </button>
      </div>
    </div>
    """
  end

  defp toast_close(js \\ %JS{}, kind),
    do: js |> JS.push("lv:clear-flash", value: %{key: kind}) |> JS.hide(to: "#flash-#{kind}")

  @doc """
  The socket with every notice on the page said again, for a patch the server sends: it keeps only
  the notices said in the same event, so a refusal would go the moment the address follows the work.
  """
  @spec kept_notices(Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()
  def kept_notices(%{assigns: %{flash: flash}} = socket),
    do:
      Enum.reduce(flash, socket, fn {kind, message}, said ->
        Phoenix.LiveView.put_flash(said, kind, message)
      end)

  @doc """
  What a resize handle adds under a finger: its press area reaches 14px past it on every side.
  """
  @spec grip_reach() :: String.t()
  def grip_reach, do: @grip_reach

  attr(:id, :string, required: true)

  attr(:items, :list,
    required: true,
    doc:
      "`%{key, label, icon}` for each button, `key` a string or an atom, `icon` an icon name, such as a kind's views"
  )

  attr(:value, :any, required: true, doc: "the key of the pressed button")
  attr(:event, :string, required: true, doc: "pushed when a button is pressed")
  attr(:param, :string, default: "value", doc: "the name the pressed key is pushed under")
  attr(:marked, :list, default: [], doc: "keys drawn with an amber dot, such as unapplied code")

  attr(:button_id, :string,
    default: nil,
    doc: "the start of each button's id; `<id>-` when left out"
  )

  attr(:labels, :atom,
    values: [:wide, :never],
    default: :wide,
    doc:
      "`:wide` shows each label beside its icon while the top bar is 1280px wide or more; `:never` keeps the icons alone"
  )

  attr(:class, :string,
    default: nil,
    doc: "more classes, such as when it hides on a narrow screen"
  )

  attr(:rest, :global)

  @doc """
  A row of icon buttons of which one is pressed (`aria-pressed`): a kind's view switch and the
  page editor's device switcher. Each button has its label as its title and its `aria-label`. With
  `labels` `:wide` the label shows beside the icon while the top bar (`top_bar/1`, a CSS container
  named `topbar`) is at least 1280px wide, and the buttons are icons alone below that: the top
  bar's own width decides, not the window's. A key in `marked` carries an amber dot, such as a
  view with work not applied yet.
  """
  def segment(assigns) do
    ~H"""
    <div
      id={@id}
      role="group"
      class={["flex h-8 flex-none items-center gap-0.5 rounded-[10px] bg-(--pb-fill) p-[2px]", @class]}
      {@rest}
    >
      <button
        :for={item <- @items}
        type="button"
        id={(@button_id || "#{@id}-") <> to_string(item.key)}
        phx-click={@event}
        {%{"phx-value-#{@param}" => item.key}}
        title={item.label}
        aria-label={item.label}
        aria-pressed={to_string(to_string(@value) == to_string(item.key))}
        class={[
          "relative inline-flex h-7 min-w-[34px] items-center justify-center gap-1.5 rounded-lg text-[12px] font-semibold max-[1060px]:min-w-[30px]",
          (@labels == :wide && "px-2 @min-[1280px]/topbar:px-2.5") || "px-0",
          (to_string(@value) == to_string(item.key) &&
             "bg-(--pb-float) text-(--pb-focus) shadow-[0_1px_3px_rgba(20,18,26,.12)]") ||
            "text-(--pb-text-muted) hover:text-(--pb-focus)"
        ]}
      >
        <Panels.icon name={segment_icon(item.icon)} size={15} class="flex-none" />
        <span :if={@labels == :wide} class="hidden @min-[1280px]/topbar:inline">{item.label}</span>
        <span
          :if={to_string(item.key) in Enum.map(@marked, &to_string/1)}
          data-testid={"segment-marked-#{item.key}"}
          class="absolute right-1 top-1 size-[6px] rounded-full bg-(--pb-warning-solid)"
        />
      </button>
    </div>
    """
  end

  defp segment_icon(icon) when is_atom(icon), do: icon
  defp segment_icon(icon), do: Panels.known_icon(icon) || :box

  attr(:id, :string, default: "pb-stage")
  attr(:label, :string, required: true, doc: "the button's words, such as \"Publish v3\"")
  attr(:event, :string, default: "stage_publish", doc: "pushed when the button is pressed")

  attr(:state, :atom,
    default: :changes,
    values: [:changes, :blocked, :live],
    doc:
      "the look: `:changes` there is something to publish, `:blocked` something stops it, `:live` nothing new since the last publish"
  )

  attr(:items, :list,
    default: [],
    doc:
      "the menu's items: `%{key, label, event, value}`, `value` the map pushed with `event`; a `description` and an `icon` are drawn too"
  )

  attr(:problems, :integer,
    default: 0,
    doc:
      "the errors that stop a publish: the button is then `:blocked` and says how many on hover"
  )

  attr(:refusal, :string,
    default: nil,
    doc:
      "why this page may not publish now, such as \"Only the editor publishes\"; dulls the button"
  )

  attr(:publish?, :boolean,
    default: true,
    doc: "whether this person may publish; without it the button is dulled, with a lock"
  )

  attr(:locked, :string,
    default: nil,
    doc: "the dulled button's hover words for a person who may not publish"
  )

  @doc """
  The top bar's split button that publishes, and the menu under its caret: 32px, the page
  editor's look, in one of four states (`data-state`):

    * `changes`: the violet gradient, "Publish v4".
    * `blocked`: a rose tint with a red corner dot, so it reads as held; on hover it says how many things to fix first
      (`problems`, or the kind's `stage state` answering `:blocked`). No number inside: the title
      block's count chip says it once.
    * `live`: the quiet violet tint the page editor's draft stage wears; nothing new to publish.
    * `locked`: for a person who may not publish (`publish?` false), a dulled "Publish" with a
      lock that says why on hover; the caret's menu still opens.

  A `refusal` (the page only watches) dulls the button whatever the state, and says why.
  """
  def stage(assigns) do
    assigns =
      assign(assigns,
        menu: "##{assigns.id}-menu",
        look: stage_look(assigns.publish?, assigns.problems, assigns.state)
      )

    ~H"""
    <div
      id={@id}
      data-state={@look}
      role="group"
      aria-label={@label}
      class="relative flex flex-none"
      phx-click-away={Panels.menu_close(@menu)}
    >
      <button
        type="button"
        id={"#{@id}-main"}
        data-primary={@look == :changes && "true"}
        phx-click={@look != :locked && @event}
        disabled={@look == :locked or @refusal != nil}
        title={@refusal || stage_title(@look, @problems, @locked)}
        aria-label={@label}
        class={[
          "relative inline-flex h-8 items-center gap-[7px] px-[13px] text-[12px] font-bold disabled:cursor-not-allowed max-[1000px]:px-2.5",
          (@items != [] && "rounded-l-[9px]") || "rounded-[9px]",
          stage_face(@look),
          @look != :locked && "disabled:opacity-50 disabled:shadow-none"
        ]}
      >
        <Panels.icon name={stage_icon(@look)} size={14} />
        <span data-role="pb-lbl" class="max-[700px]:sr-only">
          {(@look == :locked && gettext("Publish")) || @label}
        </span>
        <span
          :if={@look == :blocked}
          id={"#{@id}-blocked"}
          aria-hidden="true"
          class="absolute -right-[3px] -top-[3px] size-2 rounded-full bg-(--pb-danger-solid) ring-2 ring-(--pb-chrome)"
        />
      </button>
      <button
        :if={@items != []}
        type="button"
        id={"#{@id}-caret"}
        phx-click={Panels.menu_toggle(@menu)}
        title={gettext("More ways")}
        aria-label={gettext("More ways")}
        aria-haspopup="menu"
        class={[
          "grid h-8 w-7 place-items-center rounded-r-[9px]",
          stage_caret(@look)
        ]}
      >
        <Panels.icon name={:chevron} size={13} class="rotate-90" />
      </button>
      <div
        :if={@items != []}
        id={"#{@id}-menu"}
        role="menu"
        phx-window-keydown={Panels.menu_close(@menu)}
        phx-key="escape"
        class="absolute right-0 top-[40px] z-[70] hidden w-64 rounded-xl border border-(--pb-border) bg-(--pb-float) p-[5px] shadow-[0_16px_44px_rgba(20,18,26,.2)]"
      >
        <button
          :for={item <- @items}
          type="button"
          role="menuitem"
          id={"#{@id}-#{item.key}"}
          disabled={item[:disabled] == true}
          phx-click={Panels.menu_close(@menu) |> JS.push(item.event, value: item[:value] || %{})}
          class="flex w-full items-start gap-[9px] rounded-[9px] px-2.5 py-[9px] text-left hover:bg-(--pb-work) disabled:opacity-50"
        >
          <span class="grid size-[26px] flex-none place-items-center rounded-[8px] bg-(--pb-fill) text-(--pb-text-muted)">
            <Panels.icon name={item[:icon] || :chevron} size={13} />
          </span>
          <span class="min-w-0 flex-1">
            <span class="block font-['Space_Grotesk'] text-[12px] font-bold text-(--pb-text)">
              {item.label}
            </span>
            <span
              :if={item[:description]}
              class="mt-0.5 block text-[10.5px] font-medium leading-[1.45] text-(--pb-text-muted)"
            >
              {item.description}
            </span>
          </span>
        </button>
      </div>
    </div>
    """
  end

  defp stage_look(false, _problems, _state), do: :locked
  defp stage_look(true, problems, _state) when problems > 0, do: :blocked
  defp stage_look(true, _problems, state), do: state

  @gradient "bg-[linear-gradient(140deg,var(--pb-focus-from),var(--pb-focus))] text-(--pb-on-signal) shadow-[0_4px_12px_rgba(79,75,204,.28)]"
  @quiet "border border-(--pb-focus-line) bg-(--pb-focus-soft) text-(--pb-focus) hover:bg-(--pb-focus-soft-hover)"
  @dulled "border border-(--pb-border) bg-(--pb-work) text-(--pb-text-faint)"
  @held "border border-(--pb-danger-line) bg-(--pb-danger-soft) text-(--pb-danger) hover:bg-(--pb-danger-soft-2)"

  defp stage_face(:live), do: [@quiet, "border-r-0"]
  defp stage_face(:locked), do: [@dulled, "border-r-0"]
  defp stage_face(:blocked), do: [@held, "border-r-0"]
  defp stage_face(_publishable), do: ["border-0", @gradient]

  defp stage_caret(:live), do: [@quiet, "border-l-(--pb-focus-line)"]
  defp stage_caret(:blocked), do: [@held, "border-l-(--pb-danger-line)"]

  defp stage_caret(:locked),
    do:
      "border border-(--pb-border) bg-(--pb-chrome) text-(--pb-text-3) hover:bg-(--pb-focus-soft) hover:text-(--pb-focus)"

  defp stage_caret(_publishable),
    do: ["border-0 border-l border-l-(--pb-on-signal)/[.28]", @gradient]

  defp stage_icon(:live), do: :check
  defp stage_icon(:locked), do: :lock
  defp stage_icon(_publishable), do: :rocket

  defp stage_title(:locked, _problems, nil),
    do: gettext("You may change this draft, but not publish it.")

  defp stage_title(:locked, _problems, locked), do: locked
  defp stage_title(:live, _problems, _locked), do: gettext("Nothing new to publish")
  defp stage_title(:blocked, 0, _locked), do: gettext("Something stops a publish: open the Audit")

  defp stage_title(:blocked, count, _locked),
    do:
      gettext(
        ".input {$count :number}\n.match $count\none {{Fix 1 thing first}}\n* {{Fix {$count} things first}}",
        count: count
      )

  defp stage_title(:changes, _problems, _locked), do: nil

  attr(:undo, :string,
    default: nil,
    doc: "the change Undo takes back, in words; dulled when `nil`"
  )

  attr(:redo, :string,
    default: nil,
    doc: "the change Redo makes again, in words; dulled when `nil`"
  )

  @doc """
  The Undo and Redo icon buttons. Each names on hover the change it steps over, and is dulled when
  there is none.

  A press dispatches `pb:step` (`%{step: "undo" | "redo"}`), which the page's `PbShortcuts` hook
  pushes as a `shortcut`. A `phx-click` push would lose a quick second press: LiveView ignores a
  click on an element still waiting for the answer to its last one. Each press is one step from
  the document as the server holds it.
  """
  def history_buttons(assigns) do
    ~H"""
    <div id="pb-history-buttons" class="flex flex-none items-center gap-1">
      <button
        type="button"
        id="pb-undo-button"
        phx-click={JS.dispatch("pb:step", detail: %{step: "undo"})}
        disabled={is_nil(@undo)}
        title={(@undo && gettext("Undo: {$change}", change: @undo)) || gettext("Nothing to undo")}
        aria-label={gettext("Undo")}
        class="grid size-[30px] place-items-center rounded-[9px] border border-(--pb-border) bg-(--pb-chrome) text-(--pb-text-2) hover:bg-(--pb-hover) disabled:cursor-not-allowed disabled:text-(--pb-text-disabled) disabled:hover:bg-(--pb-chrome)"
      >
        <Panels.icon name={:undo} size={14} />
      </button>
      <button
        type="button"
        id="pb-redo-button"
        phx-click={JS.dispatch("pb:step", detail: %{step: "redo"})}
        disabled={is_nil(@redo)}
        title={(@redo && gettext("Redo: {$change}", change: @redo)) || gettext("Nothing to redo")}
        aria-label={gettext("Redo")}
        class="grid size-[30px] place-items-center rounded-[9px] border border-(--pb-border) bg-(--pb-chrome) text-(--pb-text-2) hover:bg-(--pb-hover) disabled:cursor-not-allowed disabled:text-(--pb-text-disabled) disabled:hover:bg-(--pb-chrome)"
      >
        <Panels.icon name={:redo} size={14} />
      </button>
    </div>
    """
  end

  attr(:id, :string, default: "pb-more")

  attr(:align, :atom,
    values: [:left, :right],
    default: :right,
    doc: "the menu's edge under the button"
  )

  attr(:items, :list,
    default: [],
    doc:
      "`%{event, value, icon, label}` for each item, with an optional `id`, `badge`, `hint` and `description`; `:divider` draws a line"
  )

  attr(:overflow, :list,
    default: [],
    doc:
      "the bar's buttons that may leave it for this menu, each `overflow_bar/1` of the button; drawn only while it is out"
  )

  attr(:only_overflow, :boolean,
    default: false,
    doc: "the ••• holds nothing else, so it shows only while a button is out (a toolbar's)"
  )

  slot(:inner_block, doc: "drawn above the items, such as the page editor's own entries")

  @doc """
  The ••• button of the top bar and its menu. The menu is the browser's to open and close
  (`MishkaCmsBuilderWeb.Live.Panels.menu_toggle/1`); each item closes it and pushes its event.
  The bar's buttons that left it (`overflow_bar/1`) are its first entries while they are out.
  """
  def more_menu(assigns) do
    assigns = assign(assigns, :menu, "##{assigns.id}-menu")

    ~H"""
    <div
      data-role="pb-more"
      data-overflow-more={@only_overflow && "true"}
      hidden={@only_overflow}
      phx-mounted={@only_overflow && JS.ignore_attributes(["hidden"])}
      class="relative flex-none"
      phx-click-away={Panels.menu_close(@menu)}
    >
      <button
        id={"#{@id}-btn"}
        type="button"
        phx-click={Panels.menu_toggle(@menu)}
        title={gettext("More")}
        aria-haspopup="menu"
        class="grid size-8 place-items-center rounded-[9px] border border-(--pb-border) bg-(--pb-chrome) text-(--pb-text-3) hover:bg-(--pb-focus-soft) hover:text-(--pb-focus)"
      >
        <Panels.icon name={:more} size={16} />
      </button>
      <%!-- Taller than a short screen, so it scrolls within the height below the 56px header
            (`h-14`) instead of cutting off its last entries. On a phone it is as wide as the bar,
            wherever its button stands, so no entry runs past the screen's edge. --%>
      <div
        id={"#{@id}-menu"}
        role="menu"
        phx-window-keydown={Panels.menu_close(@menu)}
        phx-key="escape"
        class={[
          "absolute top-[38px] z-[70] hidden max-h-[calc(100vh-56px)] w-[236px] overflow-y-auto rounded-[13px] border border-(--pb-border) bg-(--pb-float) p-1.5 shadow-[0_18px_46px_rgba(20,18,26,.22)]",
          "max-[480px]:fixed max-[480px]:left-2 max-[480px]:right-2 max-[480px]:top-[52px] max-[480px]:w-auto",
          (@align == :left && "left-0") || "right-0"
        ]}
      >
        <.more_item
          :for={item <- @overflow}
          id={"#{item.for}-overflow"}
          menu={@menu}
          data-overflow-for={item.for}
          hidden
          phx-mounted={JS.ignore_attributes(["hidden"])}
          event={item.event}
          value={item.value}
          icon={item.icon}
          label={item.label}
          checked={item.checked}
          badge={item.badge}
        />
        {render_slot(@inner_block)}
        <%= for item <- @items do %>
          <span :if={item == :divider} class="mx-1.5 my-1 block h-px bg-(--pb-divider)" />
          <.more_item :if={item != :divider} menu={@menu} {item} />
        <% end %>
      </div>
    </div>
    """
  end

  attr(:id, :string, default: nil)
  attr(:menu, :string, default: "#pb-more-menu", doc: "the menu the item closes when pressed")

  attr(:event, :any,
    required: true,
    doc: "the event pushed with `value`, or a `Phoenix.LiveView.JS`"
  )

  attr(:value, :map, default: %{})
  attr(:icon, :atom, required: true)
  attr(:label, :string, required: true)
  attr(:badge, :string, default: nil)
  attr(:disabled, :boolean, default: false)

  attr(:hint, :string,
    default: nil,
    doc: "a small state note before the badge — an undo position"
  )

  attr(:description, :string,
    default: nil,
    doc: "a sentence UNDER the label saying what the item does"
  )

  attr(:accent, :boolean, default: false, doc: "a violet glyph — the palette's own entry")
  attr(:state_badge, :boolean, default: false, doc: "the badge reports state, not a shortcut")

  attr(:checked, :boolean,
    default: nil,
    doc: "a toggle's state (`aria-checked`), with a check while on: a pressed bar button's entry"
  )

  attr(:rest, :global)

  @doc """
  One item of the ••• menu: its icon, its label with a sentence under it, and a state note or a
  shortcut at its end. Pressing it closes the menu and pushes `event` with `value`.

  A description goes under the thing it describes, so the titles are read first and the rest only
  when one of them is the answer. `hint` stays on the title's line: a state note the size of a
  badge, such as the undo position "3/12". A state badge is violet because it says what the
  editor is doing; a shortcut badge is grey because it says what to press.
  """
  def more_item(assigns) do
    ~H"""
    <button
      id={@id}
      type="button"
      role={(is_nil(@checked) && "menuitem") || "menuitemcheckbox"}
      aria-checked={@checked != nil && to_string(@checked)}
      disabled={@disabled}
      phx-click={JS.concat(Panels.menu_close(@menu), bar_click(@event, @value))}
      class="flex w-full items-start gap-2.5 rounded-[9px] p-[9px] text-left hover:bg-(--pb-work) disabled:cursor-not-allowed disabled:opacity-50 disabled:hover:bg-transparent"
      {@rest}
    >
      <Panels.icon
        name={@icon}
        size={15}
        class={"mt-[1px] flex-none " <> ((@accent && "text-(--pb-focus)") || "text-(--pb-text-muted)")}
      />
      <span class="min-w-0 flex-1">
        <span class="block text-[12px] font-semibold text-(--pb-text)">{@label}</span>
        <span
          :if={@description}
          class="mt-0.5 block text-[10.5px] font-medium leading-[1.45] text-(--pb-text-muted)"
        >
          {@description}
        </span>
      </span>
      <span
        :if={@hint}
        class="mt-[2px] font-['Space_Grotesk'] text-[9.5px] font-medium text-(--pb-text-faint)"
      >
        {@hint}
      </span>
      <Panels.icon
        :if={@checked}
        name={:check}
        size={13}
        class="mt-[1px] flex-none text-(--pb-focus)"
      />
      <span
        :if={@badge}
        class={[
          "mt-[1px] flex-none rounded-[5px] px-1.5 py-0.5 font-['Space_Grotesk'] text-[9.5px] font-bold",
          (@state_badge && "bg-(--pb-focus-soft) text-(--pb-focus)") ||
            "bg-(--pb-fill) text-(--pb-text-muted)"
        ]}
      >
        {@badge}
      </span>
    </button>
    """
  end

  attr(:commands, :list, required: true, doc: "the `builder:commands` registry, permitted")
  attr(:goto, :list, required: true, doc: "the admin pages to jump to, from the sidebar menu")
  attr(:command_query, :string, default: "")

  attr(:submit, :string,
    default: "command_query",
    doc:
      "the event Enter in the search sends with the typed `value`; a page that runs the first match (`first_match/3`) names its own"
  )

  @doc """
  ⌘K — actions first, then the admin routes to jump to. A command is pushed as its key, which the
  editor answers by that name; one whose `config` names an `event` is pushed as that event with
  its `value` and closes the palette, so it does what the button it stands for does. Escape closes
  it, from its search too, so it is marked `data-pb-modal`: the keyboard hook leaves the key to it.
  """
  def command_palette(assigns) do
    ~H"""
    <div
      id="pb-command"
      data-pb-modal
      phx-window-keydown={JS.push("toggle_command", value: %{open: false})}
      phx-key="escape"
      class={[
        "fixed inset-0 z-[95] flex items-start justify-center bg-(--pb-scrim)/[.44] px-5 pt-[11vh]",
        full_bleed(:shade)
      ]}
      phx-mounted={Panels.modal_in("#pb-command > div")}
      phx-remove={Panels.modal_out("#pb-command > div")}
    >
      <%!-- `phx-click-away` belongs on the PANEL, not on the backdrop. On a full-screen backdrop no
            click is ever "away" from it, so the overlay never closed — which is why clicking outside
            the Studio did nothing. --%>
      <div
        phx-click-away="toggle_command"
        class={[
          "flex max-h-[70vh] w-full max-w-[560px] flex-col overflow-hidden rounded-[16px] bg-(--pb-float) shadow-[0_30px_80px_rgba(20,18,26,.42)]",
          full_bleed(:box)
        ]}
      >
        <div class="flex items-center gap-2.5 border-b border-(--pb-divider) px-4 py-3">
          <Panels.icon name={:search} size={17} class="text-(--pb-text-faint)" />
          <%!-- A form for the same reason as the palette's search: see `palette/1`. --%>
          <form
            id="pb-command-form"
            phx-change="command_query"
            phx-submit={@submit}
            class="relative flex-1"
          >
            <input
              id="pb-command-input"
              type="text"
              name="value"
              phx-mounted={JS.focus()}
              value={@command_query}
              phx-debounce="80"
              placeholder={gettext("Jump to a page, or run a command…")}
              autocomplete="off"
              class="peer w-full pr-[26px] text-[13.5px] font-medium text-(--pb-ink) outline-none"
            />
            <Panels.clear_field
              field="pb-command-input"
              event="command_query"
              params={%{"value" => ""}}
            />
          </form>
          <span class="rounded-[5px] bg-(--pb-fill) px-1.5 py-0.5 font-['Space_Grotesk'] text-[9.5px] font-bold text-(--pb-text-muted)">
            ESC
          </span>
        </div>
        <div class="min-h-0 flex-1 overflow-y-auto p-2 [scrollbar-width:none] [&::-webkit-scrollbar]:hidden">
          <div :if={matching_commands(@commands, @command_query) != []} class="mb-1.5">
            <h3 class="px-2.5 pb-1.5 pt-2 text-[9.5px] font-bold uppercase tracking-[0.11em] text-(--pb-text-muted)">
              {gettext("Actions")}
            </h3>
            <button
              :for={command <- matching_commands(@commands, @command_query)}
              type="button"
              id={"pb-cmd-#{command.key}"}
              phx-click={command_click(command)}
              class="flex w-full items-center gap-[11px] rounded-[10px] px-2.5 py-[9px] text-left hover:bg-(--pb-work)"
            >
              <span class="grid size-[26px] flex-none place-items-center rounded-[8px] bg-(--pb-fill-2) text-(--pb-text-muted)">
                <Panels.icon name={Panels.icon_name(command.icon)} size={14} />
              </span>
              <span class="min-w-0 flex-1">
                <span class="block truncate text-[12.5px] font-semibold text-(--pb-text)">
                  {translate(command.label)}
                </span>
                <span
                  :if={command.description}
                  class="mt-px block truncate text-[10.5px] font-medium text-(--pb-text-muted)"
                >
                  {translate(command.description)}
                </span>
              </span>
              <span
                :if={command.shortcut}
                class="flex-none rounded-[5px] bg-(--pb-fill) px-1.5 py-0.5 font-['Space_Grotesk'] text-[9.5px] font-bold text-(--pb-text-muted)"
              >
                {command.shortcut}
              </span>
            </button>
          </div>

          <%!-- "Go to" is the real admin menu, permission-filtered by `MishkaCmsCore.Sidebar.menu/1`,
                so the palette can never offer someone a page they would be refused. --%>
          <div :if={matching_targets(@goto, @command_query) != []}>
            <h3 class="px-2.5 pb-1.5 pt-2 text-[9.5px] font-bold uppercase tracking-[0.11em] text-(--pb-text-muted)">
              {gettext("Go to")}
            </h3>
            <.link
              :for={target <- matching_targets(@goto, @command_query)}
              href={target.path}
              id={"pb-goto-#{target.key}"}
              class="flex w-full items-center gap-[11px] rounded-[10px] px-2.5 py-[9px] text-left hover:bg-(--pb-work)"
            >
              <span class="grid size-[26px] flex-none place-items-center rounded-[8px] bg-(--pb-focus-soft) text-(--pb-focus)">
                <Panels.icon name={goto_icon(target)} size={14} />
              </span>
              <span class="min-w-0 flex-1">
                <span class="block truncate text-[12.5px] font-semibold text-(--pb-text)">
                  {translate(target.label)}
                </span>
                <span class="mt-px block truncate font-['Space_Grotesk'] text-[10.5px] font-medium text-(--pb-text-muted)">
                  {target.path}
                </span>
              </span>
            </.link>
          </div>

          <p
            :if={
              matching_commands(@commands, @command_query) == [] &&
                matching_targets(@goto, @command_query) == []
            }
            class="px-2.5 py-10 text-center text-[12.5px] font-medium text-(--pb-text-muted)"
          >
            {gettext("No matches.")}
          </p>
        </div>
      </div>
    </div>
    """
  end

  @doc """
  The admin pages ⌘K offers to jump to: the viewer's own sidebar menu (`MishkaCmsCore.Sidebar.menu/1`),
  so it never offers a page they would be refused.
  """
  @spec goto_targets(map() | nil) :: [map()]
  def goto_targets(actor) do
    %{main: main, footer: footer} = Sidebar.menu(actor)

    (main ++ footer)
    |> Enum.flat_map(fn
      %{items: items} -> items
      item -> [item]
    end)
    |> Enum.map(&%{key: &1.key, label: &1.label, path: &1.path, icon: &1.icon})
  end

  # The sidebar names its icons as heroicons; this panel draws its own inline set. Only the menu's
  # own names are translated, and anything else falls through to the chevron — a wrong glyph reads as
  # a different destination, which is worse than a neutral one.
  @goto_icons %{
    "hero-home" => :page,
    "hero-map-pin" => :nav,
    "hero-rectangle-group" => :grid,
    "hero-squares-2x2" => :grid,
    "hero-document-text" => :draft,
    "hero-exclamation-triangle" => :shield,
    "hero-photo" => :image,
    "hero-paint-brush" => :sparkle,
    "hero-code-bracket" => :code,
    "hero-users" => :key,
    "hero-user" => :key,
    "hero-shield-check" => :shield,
    "hero-bell" => :comment,
    "hero-cog-6-tooth" => :sliders,
    "hero-book-open" => :list,
    "hero-folder" => :gallery,
    "hero-clock" => :history,
    "hero-bolt" => :bolt
  }

  defp goto_icon(%{icon: icon}) when is_binary(icon), do: Map.get(@goto_icons, icon, :chevron)
  defp goto_icon(_target), do: :chevron

  defp command_click(%{config: %{event: event} = config}) when is_binary(event),
    do: event |> JS.push(value: config[:value] || %{}) |> JS.push("toggle_command")

  defp command_click(%{key: key}), do: key

  @doc """
  What Enter in ⌘K runs for `query`: the first action that matches it, else the first page to jump
  to, as the palette lists them; `nil` when nothing matches.
  """
  @spec first_match([map()], [map()], String.t()) ::
          {:command, map()} | {:goto, map()} | nil
  def first_match(commands, goto, query) do
    case {matching_commands(commands, query), matching_targets(goto, query)} do
      {[command | _rest], _targets} -> {:command, command}
      {[], [target | _rest]} -> {:goto, target}
      {[], []} -> nil
    end
  end

  defp matching_commands(commands, ""), do: commands

  defp matching_commands(commands, query) do
    needle = String.downcase(query)

    Enum.filter(commands, fn command ->
      contains?(translate(Descriptor.label(command)), needle) ||
        contains?(translate(command.description), needle)
    end)
  end

  defp matching_targets(targets, ""), do: targets

  defp matching_targets(targets, query) do
    needle = String.downcase(query)
    Enum.filter(targets, &(contains?(translate(&1.label), needle) || contains?(&1.path, needle)))
  end

  defp contains?(nil, _needle), do: false
  defp contains?(text, needle), do: String.contains?(String.downcase(text), needle)

  # A stable colour per author, from the prototype's own three. Deterministic rather than random so
  # the same person keeps the same dot between renders and between sessions.
  @avatar_colours ~w(#5b57d6 #1f9d6b #c07a2a #b5495f #2f7fb5)

  @doc """
  A stable colour for a name, for the Review thread's avatar discs.

  Public because `MishkaCmsBuilderWeb.Templates.ReviewComments` and the Review sheet draw the same discs — one answer, so
  the same person is the same colour in the sheet and anywhere else that shows them.
  """
  @spec avatar_tint(String.t() | nil) :: String.t()
  def avatar_tint(author), do: avatar_colour(author)

  @doc """
  The same disc colour as a whole Tailwind class, for a surface that paints it without a `style`.

  A class assembled around `avatar_tint/1` would be source text no Tailwind build can match, so the
  five colours are written out one clause each and the hash still chooses between them.
  """
  @spec avatar_tint_class(String.t() | nil) :: String.t()
  def avatar_tint_class(author), do: author |> avatar_colour() |> avatar_colour_class()

  defp avatar_colour(author) when is_binary(author),
    do: Enum.at(@avatar_colours, :erlang.phash2(author, length(@avatar_colours)))

  defp avatar_colour(_author), do: hd(@avatar_colours)

  defp avatar_colour_class("#1f9d6b"), do: "[background:#1f9d6b]"
  defp avatar_colour_class("#c07a2a"), do: "[background:#c07a2a]"
  defp avatar_colour_class("#b5495f"), do: "[background:#b5495f]"
  defp avatar_colour_class("#2f7fb5"), do: "[background:#2f7fb5]"
  defp avatar_colour_class(_violet), do: "[background:#5b57d6]"

  # You, then up to two others, then a "+N" for the rest — the prototype's stack, with real people in
  # it, each a map of the letters, the class that paints the disc and the name the chip is read as.
  #
  # A PERSON'S COLOUR IS THEIR NOTES' COLOUR: `avatar_colour/1` of the name a note's byline shows,
  # which is what `MishkaCmsBuilderWeb.Templates.ReviewComments` hashes. Five colours for any number
  # of people means two can land on one, so a colour already in the stack passes to the next free
  # one — the stack is where two discs side by side have to differ, and it never holds more than
  # three people.
  defp avatars(user, editors, working) do
    me = Presence.name(user, user)

    people =
      [{Presence.initials(user), me, gettext("{$name} (you)", name: me), false, false}] ++
        Enum.map(
          Enum.take(editors, 2),
          &{&1.initials, &1.name, &1.name, is_binary(&1[:agent]), Map.has_key?(working, &1.id)}
        )

    {chips, _taken} =
      Enum.map_reduce(people, MapSet.new(), fn {initials, name, label, agent?, working?}, taken ->
        colour = free_colour(avatar_colour(name), taken)

        {%{
           initials: initials,
           name: label,
           agent?: agent?,
           working?: working?,
           tone: avatar_colour_class(colour) <> " text-white"
         }, MapSet.put(taken, colour)}
      end)

    chips ++ overflow(Enum.drop(editors, 2))
  end

  defp free_colour(colour, taken) do
    case MapSet.member?(taken, colour) do
      false ->
        colour

      true ->
        start = Enum.find_index(@avatar_colours, &(&1 == colour))

        Enum.find(rotate(@avatar_colours, start), colour, &(not MapSet.member?(taken, &1)))
    end
  end

  defp rotate(list, at), do: Enum.drop(list, at) ++ Enum.take(list, at)

  defp overflow([]), do: []

  defp overflow(rest),
    do: [
      %{
        initials: "+#{length(rest)}",
        name: Enum.map_join(rest, ", ", & &1.name),
        agent?: false,
        working?: false,
        tone: "bg-(--pb-fill) text-(--pb-text-muted)"
      }
    ]

  # Everybody in the session by name, you first — what the narrow bar's count chip is read as.
  defp editor_names(user, editors) do
    me = Presence.name(user, user)

    Enum.join([gettext("{$name} (you)", name: me) | Enum.map(editors, & &1.name)], ", ")
  end

  defp avatars_title([]), do: gettext("Only you are editing this")

  defp avatars_title(editors),
    do:
      gettext(
        ".input {$count :number}\n.match $count\none {{You and {$count} other editing this}}\n* {{You and {$count} others editing this}}",
        count: length(editors)
      )

  defp translate(text) when is_binary(text), do: Gettext.gettext(MishkaCmsCore.Gettext, text)
  defp translate(other), do: other
end
