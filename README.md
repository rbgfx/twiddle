<h1 align="center">Twiddle</h1>

<p align="center">A headless-friendly immediate-mode UI toolkit for Ruby graphics.</p>

<p align="center">
  <a href="https://rubygems.org/gems/twiddle"><img src="https://badge.fury.io/rb/twiddle.svg" alt="Gem Version"></a>
  <a href="https://rubygems.org/gems/twiddle"><img src="https://img.shields.io/gem/dt/twiddle?label=downloads" alt="Downloads"></a>
  <a href="https://www.ruby-lang.org/"><img src="https://img.shields.io/badge/ruby-%3E%3D3.1-CC342D?logo=ruby&amp;logoColor=white" alt="Ruby Version"></a>
  <a href="LICENSE.txt"><img src="https://img.shields.io/badge/license-MIT-750014.svg" alt="License"></a>
</p>

[Features](#features) · [Installation](#installation) · [Quick Start](#quick-start) · [RBGL Integration](#rbgl-integration)

***

Twiddle renders compact controls into Tessel images and accepts plain event hashes, so the same UI can run in tests, a headless renderer, or an RBGL window.

## Features

- Buttons, checkboxes, radios, combo boxes, list boxes, sliders, drags, text fields, text areas, and color editors.
- Columns and tables, tabs, progress bars, plots, collapsing headers, tooltips, and windows that move, resize, and scroll.
- Deterministic widget IDs with duplicate detection in debug mode.
- Logical coordinates with configurable rendering and input scale.
- Keyboard text input, mouse events, wheel scrolling, and modifier keys.
- Pure image rendering with an optional RBGL event and presentation adapter.

## Installation

Add Twiddle to your Gemfile:

~~~ruby
gem "twiddle"
~~~

Then run:

~~~sh
bundle install
~~~

Or install the released gem:

~~~sh
gem install twiddle
~~~

### Requirements

- Ruby 3.1 or newer.
- Tessel and Glyphic are installed as runtime dependencies; RBGL integration is optional.

## Quick Start

~~~ruby
require "tessel"
require "twiddle"

image = Tessel::Image.new(480, 320, fill: "#101827")
ui = Twiddle::Context.new

ui.frame(events: []) do |g|
  g.window("Parameters") do
    g.slider("speed", 1.0, 0.0..4.0)
  end
end

ui.render(image)
image.write("ui.png")
~~~

The built-in font has the letters of European languages. Pass <code>font:</code> for
others, for example for Japanese text:

~~~ruby
font = Glyphic.system_font("Hiragino Sans", "Noto Sans CJK JP", size: 13, antialias: true)
ui = Twiddle::Context.new(font: font)
~~~

Pass <code>delta_time:</code> to <code>frame</code> for tooltip timing and
provide raw events with types such as <code>:mouse_press</code>,
<code>:mouse_move</code>, <code>:scroll</code>, and <code>:key_press</code>.

### Widgets

Call the widgets inside <code>window</code>, which takes a title and the initial
<code>x</code>, <code>y</code>, <code>width</code>, and <code>height</code>. Drag
the title to move a window and its bottom right corner to resize it. Pass
the current value to a widget and keep the value that it returns:

~~~ruby
size = 12
color = [90, 180, 120]
outline = false
frame_times = [16, 18, 15, 22, 17]

ui.frame(events: []) do |g|
  g.window("Brush", x: 10, y: 10, width: 260, height: 300) do
    size = g.slider("size", size, 1..40)
    color = g.color_edit("color", color)
    outline = g.checkbox("outline", outline)
    g.button("reset") { size = 10 }
    g.plot_lines("ms", frame_times)
  end
end
~~~

| Widget | Returns |
| --- | --- |
| <code>button(label)</code> | <code>true</code> after a click |
| <code>checkbox(label, value)</code> | <code>true</code> or <code>false</code> |
| <code>radio(label, selected, value)</code> | the selected value; draw one for each value |
| <code>slider(label, value, range)</code> | a number, or an Integer if <code>value</code> is one; a click with Control or Command opens a text field; <code>logarithmic: true</code> suits ranges such as <code>20..20_000</code> |
| <code>range_slider(label, low..high, range)</code> | a Range with two ends that the user drags, of Integers if both ends are |
| <code>drag(label, value, speed: 1.0, range: nil)</code> | a number |
| <code>input_number(label, value, range:, step: nil)</code> | a number |
| <code>input_text(label, value)</code>, <code>text_area(label, value)</code> | a String |
| <code>color_edit(label, value)</code> | an array of 3 or 4 channels from 0 to 255 |
| <code>combo</code>, <code>list_box</code>, <code>tabs</code> <code>(label, value, options)</code> | the selected option |
| <code>menu("File" => ["Save", "Quit"])</code> | the option that was just picked, or <code>nil</code> |
| <code>context_menu(["Rename", "Delete"])</code> | the option that was just picked, or <code>nil</code>; opens with a right click on the widget before it |
| <code>collapsing_header(label)</code> | <code>true</code> while open; the block draws its widgets |
| <code>tree_node(label, open: false, selected: false)</code> | <code>true</code> after a click; the block draws the rows below it |
| <code>label(text, wrap: false, color: nil)</code>, <code>progress_bar(value)</code>, <code>plot_lines(label, values)</code>, <code>plot_bars(label, values)</code> | no value to keep; <code>wrap: true</code> continues long text in the next line; <code>progress_bar</code> takes 0 to 1, and the plots take <code>minimum:</code> and <code>maximum:</code> to keep their scale, and show the value under the mouse |
| <code>image(source, width: nil, height: nil)</code> | no value to keep; draws a <code>Tessel::Image</code>, no wider than its window |

Every widget with a value also accepts a block, and calls it with the new value
when it changes. The block of a button runs after a click.
<code>same_line</code>, <code>spacing</code>, <code>separator</code>,
<code>indent</code>, <code>unindent</code>, and <code>columns</code> arrange the widgets, and
<code>tooltip(text)</code> explains the widget before it. A label is also the ID
of its widget. Add a suffix that starts with <code>##</code>, which is not shown,
to use the same label twice. In a loop, <code>push_id(item)</code> does the same for
all widgets up to <code>pop_id</code>. With a block, <code>push_id</code> and
<code>indent</code> end after it.

### Colors

<code>theme:</code> changes the colors. <code>Twiddle::LIGHT_THEME</code> suits pale programs, and
<code>theme</code> replaces single colors at any time, also inside of <code>frame</code>:

~~~ruby
ui = Twiddle::Context.new(theme: Twiddle::LIGHT_THEME)
ui.theme(accent: "#e11d48")
~~~

<code>ui.theme.keys</code> lists the names, and <code>ui.theme(Twiddle::DEFAULT_THEME)</code> returns to the
dark colors.

### Disabled widgets

<code>disabled</code> draws the widgets of its block paler, and they ignore the
mouse and the keyboard. Pass a condition to disable them only while it is true:

~~~ruby
shadows = true
softness = 0.5

ui.frame(events: []) do |g|
  g.window("Video") do
    shadows = g.checkbox("shadows", shadows)
    g.disabled(!shadows) { softness = g.slider("softness", softness, 0.0..1.0) }
  end
end
~~~

### Remember the windows

<code>layout</code> returns the place and size of every window, and
<code>layout=</code> restores them. The windows then open where the user left them.
Both use plain hashes that fit into a JSON file:

~~~ruby
require "json"

ui.layout = JSON.parse(File.read("layout.json")) if File.exist?("layout.json")
ui.frame(events: []) { |g| g.window("Scene") { g.label("Drag my title") } }
File.write("layout.json", JSON.pretty_generate(ui.layout))
~~~

A window whose place is outside of the image moves back until its title is visible.

### Close a window

The button in the title folds a window. Pass <code>on_close:</code> for a second one that
closes it. The program keeps whether the window is open:

~~~ruby
help = true

ui.frame(events: []) do |g|
  g.window("Scene") { help = true if g.button("help") }
  g.window("Help", x: 260, width: 210, on_close: -> { help = false }) { g.label("Drag to turn the scene.") } if help
end
~~~

### Dialogs

A window with <code>modal: true</code> stays in front of all others and shades
them. They ignore the mouse and the keyboard, and so should your program, because
<code>wants_mouse?</code> and <code>wants_keyboard?</code> are true. The window
opens in the center of the image. Draw it for as long as the question is open:

~~~ruby
asking = false

ui.frame(events: []) do |g|
  g.window("Scene") { asking = true if g.button("delete") }
  if asking
    g.window("Delete the scene?", width: 230, height: 70, modal: true) do
      asking = false if g.button("cancel")
      g.same_line
      g.button("delete") { asking = false }
    end
  end
end
~~~

### Columns and tables

<code>columns</code> takes the width of each column. A <code>nil</code> width
gets an equal share of the space that is left in the window, and a number such as
<code>columns(2)</code> makes equal columns. <code>next_column</code> continues
in the next column, or starts a new row after the last one. Rows are as high as
their tallest cell, so this draws a table:

~~~ruby
Item = Struct.new(:name, :size, :visible)
items = %w[Cube Sphere Teapot].map { |name| Item.new(name, 1.0, true) }

ui.frame(events: []) do |g|
  g.window("Objects", width: 360) do
    g.columns([60, nil, 90]) do
      items.each do |item|
        g.label(item.name)
        g.next_column
        item.size = g.slider("##size-#{item.name}", item.size, 0.1..4.0)
        g.next_column
        item.visible = g.checkbox("show###{item.name}", item.visible)
        g.next_column
      end
    end
  end
end
~~~

A cell can hold several widgets, or <code>columns</code> again. Widgets without
a <code>width</code> become narrower to fit their column, and what still does not
fit is cut off. Labels that appear beside a widget need that space too, so hide
them with <code>##</code> in narrow columns.

### Combo boxes

<code>combo</code> shows the selected value and opens a list of the options
above the other widgets. The list opens upward near the bottom of the image, and
the mouse wheel scrolls a list that does not fit. It returns the selected
option, and it calls the block when the selection changes:

~~~ruby
shading = g.combo("shading", shading, %i[flat gouraud phong])
~~~

### Menus

<code>menu</code> draws a row of names that open lists of commands. It returns
the command in the frame in which the user picks it, and <code>nil</code> in all
others. Call it before the first window for a menu bar at the top of the image,
or inside a window:

~~~ruby
ui.frame(events: []) do |g|
  case g.menu("File" => ["New", "Save", "Quit"], "Edit" => ["Undo", "Redo"])
  when "Save" then save_scene
  when "Quit" then running = false
  end
end
~~~

While a list is open, moving the pointer to another name opens that list.
Options can be any objects with <code>to_s</code>, such as symbols.

<code>context_menu</code> opens its list at the pointer when the user presses the right mouse
button over the widget before it. It needs events with a <code>button_name</code>, which
RBGL 1.1.0 or newer sends:

~~~ruby
g.tree_node("notes.txt")
case g.context_menu(%w[Rename Delete])
when "Rename" then renaming = true
when "Delete" then delete_file
end
~~~

### Trees

<code>tree_node</code> draws one row of a tree, for example of the parts of a scene
or the files of a folder. A click opens or closes a row with a block. The program
keeps what is selected:

~~~ruby
scene = { "Robot" => { "Head" => {}, "Left arm" => { "Hand" => {} }, "Right arm" => { "Hand" => {} } }, "Lamp" => {} }
selected = %w[Robot Head]

draw = lambda do |g, parts, path|
  parts.each do |name, children|
    here = [*path, name]
    below = proc { draw.call(g, children, here) } if children.any?
    selected = here if g.tree_node(name, open: path.empty?, selected: here == selected, &below)
  end
end

ui.frame(events: []) { |g| g.window("Scene") { draw.call(g, scene, []) } }
~~~

Rows in different branches can have the same name.

### Tabs and list boxes

<code>tabs</code> shows a row of names and returns the selected one, so the
program decides which widgets to draw. It returns the first name when the
selected one is <code>nil</code> or missing. <code>list_box</code> works like
<code>combo</code>, but its list stays open. It shows <code>rows</code> options
at a time, and the mouse wheel scrolls the others:

~~~ruby
tab = object = nil
objects = (1..40).map { |number| "Mesh #{number}" }
size = 1.0

ui.frame(events: []) do |g|
  g.window("Editor") do
    tab = g.tabs("view", tab, %w[Objects Render])
    case tab
    when "Objects" then object = g.list_box("##objects", object, objects, rows: 5)
    when "Render" then size = g.slider("size", size, 0.1..4.0)
    end
  end
end
~~~

Keep the variables outside the frame loop. Both methods call their block when
the selection changes. The label of a list box appears to the right of the list,
as in text fields, and <code>tabs</code> uses its label only as an ID.

### Text fields

The label appears to the right of the field. Start the label with
<code>##</code> to hide it.

A click focuses a field and puts the cursor at the end of the text. A click on
the focused field moves the cursor. Left, Right, Home, End, Backspace, and
Delete edit the text. Drag the mouse, or hold Shift with Left, Right, Home, or
End, to select a part of the text. Two clicks select a word, and three the whole
text, or a paragraph in a text area. With Option, or Control outside of macOS,
Left and Right move by words, and Backspace and Delete remove a word. With
Command they do the same up to the start or the end of the line. Tab and Shift-Tab move between the fields of
the current frame. Enter and Escape leave the field.
<code>wants_keyboard?</code> is true while a field has focus.

<code>hint:</code> shows a pale text while a field or a text area is empty.
<code>password: true</code> shows a star for each character, and does not let
the user copy the text:

~~~ruby
name = ui.input_text("User", name, hint: "name@example.com")
secret = ui.input_text("Password", secret, password: true)
~~~

Command or Control with C, X, V, and A copies, cuts, pastes, and selects the
text. Copy and cut take the selection, or the whole field when nothing is
selected. Command or Control with Z takes back the last change, and with Shift-Z
or Y repeats it. A field remembers its last 100 changes until the program passes
in another text. By default the clipboard stays inside this context. <code>Twiddle::RBGL.attach</code> uses the clipboard of the system when
<code>window.clipboard_available?</code> is true. For other programs, pass an
object with the methods <code>clipboard_text</code> and
<code>clipboard_text=</code>:

~~~ruby
clipboard = Struct.new(:clipboard_text).new("Ada")
ui = Twiddle::Context.new(clipboard: clipboard)
~~~

### Text areas

<code>text_area</code> edits text of several lines in the same way. It shows
<code>rows</code> lines at a time, wraps the ones that do not fit in its width,
and scrolls with the cursor and the mouse wheel:

~~~ruby
notes = "Shopping list:\n- apples"

ui.frame(events: []) do |g|
  g.window("Notes", width: 320) do
    notes = g.text_area("##notes", notes, rows: 8, width: 300)
  end
end
~~~

A click places the cursor. Up, Down, Page Up, and Page Down move between lines,
and with Shift they extend the selection. Home and End move inside of a line.
Enter starts a new line, so leave the area with Escape, Tab, or a click
elsewhere. Copy and cut do nothing while no text is selected.

### Sharing the mouse and the keyboard

Check <code>wants_mouse?</code> and <code>wants_keyboard?</code> after
<code>frame</code>, and ignore the input in the rest of the program while they
are true. <code>wants_mouse?</code> is true while the pointer is over a window,
a widget, or an open list. A drag belongs to the side where it started until the
button is released, so a camera keeps turning when the pointer crosses a window.
<code>wants_mouse_at?(x, y)</code> answers for another position, for programs
that handle a press before they call <code>frame</code>.

## RBGL integration

Attach Twiddle to an RBGL window. In each frame, describe the widgets and then
render them over an image of the scene:

~~~ruby
require "rbgl"
require "twiddle/rbgl"

window = RBGL::GUI::Window.new(width: 640, height: 480, title: "Scene")
gui = Twiddle::RBGL.attach(window)
speed = 1.0

until window.should_close?
  gui.frame do |g|
    g.window("Parameters") { speed = g.slider("speed", speed, 0.0..4.0) }
  end

  window.context.clear(color: Larb::Color.rgb(0.1, 0.1, 0.2))
  scene = window.context.framebuffer.to_rgba_bytes
  gui.render_to(Tessel::Image.from_rgba(window.width, window.height, scene))
  sleep 1.0 / 60
end
window.close
~~~

<code>frame</code> polls the events of the window, and <code>render_to</code>
presents the image with <code>set_pixels</code>. Use this loop instead of
<code>Window#run</code>, which reads the events and presents the framebuffer
itself. Call <code>render_to</code> without an image to show only the widgets.
Resizing the window needs no extra code. Pass <code>scale: 2.0</code> to
<code>attach</code> for larger widgets; mouse positions follow the scale.

Add this after <code>gui.frame</code> to turn a camera by dragging the scene but
not the widgets. It needs an RBGL version newer than 1.0.2:

~~~ruby
position = window.mouse_position
if last && window.mouse_down?(:left) && !gui.wants_mouse?
  yaw += (position[0] - last[0]) * 0.01
end
last = position
~~~

Pass the events yourself to use them in both places, for example to zoom with
the wheel:

~~~ruby
events = window.poll_events_raw
gui.frame(events: events) { |g| g.window("Parameters") { g.label("Drag or zoom") } }
events.each { |event| distance *= 0.9**(event[:dy] / 10.0) if event[:type] == :scroll && !gui.wants_mouse? }
~~~

## Development

~~~sh
bundle install
bundle exec rake verify
~~~

## Contributing

Bug reports and pull requests are welcome at [rbgfx/twiddle](https://github.com/rbgfx/twiddle).

## License

[MIT](LICENSE.txt)
