# Changelog

## [0.9.1] - 2026-12-30

- Put a widget after `same_line` beside the one before it when a window was drawn between them. It went beside the last widget of that window. The first `same_line` of a window or a column starts at its left edge.
- Let widgets outside of windows react again after `on_close:` of a window raised an error.

## [0.9.0] - 2026-12-28

- Explain a value in the place of the options or the range of a widget. `combo` showed the options as its value.
- Add `Twiddle::LIGHT_THEME`, dark letters on pale windows, for `theme:`.
- Put the cursor, the selection, and clicks at the right place in Arabic and Hebrew text, which Glyphic 0.8 draws from right to left. In a line that mixes them with other scripts, the places are not exact.
- Move by words in text fields with Option or Control and Left or Right, delete a word with Backspace or Delete, and do the same up to the ends of the line with Command.
- Select a word with two clicks and all of the text, or a paragraph in a text area, with three.
- Measure the time between frames in `Twiddle::RBGL.attach`, so that tooltips appear after half a second at any frame rate.
- Open a list of commands with a right click on a widget with `context_menu(%w[Rename Delete])`.
- Ignore the right and the middle mouse button in other widgets. On macOS, the right one clicked them.
- Show the value under the mouse in `plot_lines` and `plot_bars`.
- Treat no widget as hovered before the mouse has moved. A widget at the top left of the image was.
- Center text in buttons, titles, and fields, whatever the font. Text of the built-in font was too high, and that of loaded fonts too low.
- Make titles, buttons, fields, and list rows higher for fonts with lines of more than 18 pixels. Their text was cut off.
- Keep the bars of sliders below their captions. They covered the lower part of the text with fonts taller than 12 pixels.
- Close windows and dialogs with a button in the title: `window("Help", on_close: -> { help = false })`.
- Let `indent` and `push_id` take a block. The block was ignored, and its widgets did not appear.
- Show what to enter in an empty text field or text area with `hint:`, and hide what is typed with `input_text(label, value, password: true)`.
- Describe the whole public API in the RBS signatures. `window`, `slider`, `checkbox`, and others were missing.

## [0.8.0] - 2026-12-26

- Show long text on several lines with `label(text, wrap: true)`, and mark a warning with `color:`. A label with line breaks moves the next widget down.
- Break lines of Chinese and Japanese text in `text_area` where they may end. Punctuation started a line, and English words between the characters were cut in two.
- Require glyphic 0.3.0 or newer.
- Keep tooltips inside of the image. They were cut off at the right and the bottom edge, and long ones now have several lines.
- Add `tree_node` for trees, such as the parts of a scene or the files of a folder.
- Add `plot_bars`, for example for a histogram or the spectrum of a sound. Its bars start at zero, and negative values go down.
- Remember where the user left the windows: save `layout`, and restore it with `layout=` in the next run.
- Cut long titles of windows and long options of `combo` at their edge. They covered the marks beside them, and titles even the next window.
- Make widgets narrower in windows that are smaller than their usual width, so that the user reaches the whole range of a slider.
- Name the valid values when an option has an unknown one.

## [0.7.0] - 2026-12-26

- Add `range_slider`, whose two ends the user drags to choose a range.
- Draw frames whose text changes about 10% faster, such as a panel that shows live values.

## [0.6.0] - 2026-12-25

- Add `slider(..., logarithmic: true)` for frequencies, learning rates, and other values that span several powers of ten.
- Show enough decimals in `slider` and `drag` for small numbers. A slider over `0..0.001` showed only 0.0 or 0.001.

## [0.5.0] - 2026-12-25

- Open dialogs with `window("Delete?", modal: true)`. A modal window opens in the center of the image and shades everything behind it, which ignores the mouse and the keyboard until the window is gone.

## [0.4.0] - 2026-12-25

- Resize windows by dragging their bottom right corner, and show the scroll position when a window has more content than room. Nothing showed that a window continues below its edge. Update image snapshots of your panels.
- Add `menu`, a row of names that open lists of commands, for a menu bar or a menu in a window.
- Add `text_area` to edit text of several lines, with wrapping, scrolling, selection, the clipboard, and undo.
- Take back and repeat changes in text fields with Command or Control and Z, Shift-Z, or Y.
- Select a part of the text by dragging, or with Shift and Left, Right, Home, or End. Copy and cut take the selection, and the whole field without one.
- Type into the next field what follows a Tab in the same frame. Fast typing and slow frames lost these characters.
- Add `image` to show a `Tessel::Image`, such as a preview or a texture, in a window.
- Leave a gap of 2 pixels below buttons, checkboxes, radio buttons, combos, and headers, which looked like one widget when they followed each other. Panels with many of them become slightly taller, so update image snapshots of your panels.
- Add `disabled` to draw widgets paler and make them ignore the mouse and the keyboard, for example while another setting is off.
- Return the decimal number from `input_number` with a `step`. A step of 0.05 turned 1.15 into 1.1500000000000001 and showed it in the field. The result is a Float now unless the value is an Integer; an Integer step returned Integers for Float values too.
- Leave out what a window has scrolled away from `draw_list` and from rendering. A table with 2,000 rows takes about half the time per frame, and one with 200 rows about 30% less.

## [0.3.0] - 2026-12-24

- Copy, cut, paste, and select the text of a field with Command or Control and C, X, V, or A. `Twiddle::RBGL.attach` uses the clipboard of the window, and `Context.new(clipboard:)` accepts your own.
- Add `columns` and `next_column` to place widgets side by side and to draw tables.
- Show only the value of a `slider`, `drag`, or `combo` whose label starts with `##`. A colon appeared before it.
- Render text that repeats between frames faster. A panel with 100 widgets renders in about 60% less time.
- Draw translucent windows over a detailed picture faster, which renders a panel over a sketch in about 20% less time.
- Stop raising `NoMethodError` for key presses on Wayland, whose modifiers RBGL 1.0.2 reports as a hash.

## [0.2.0] - 2026-12-24

Panels look different from 0.1.2 because labels and spacing are fixed. A `tooltip` belongs to the widget before it now, so check where your program calls it.

- Add `list_box` to select one of several options from a scrolling list that stays open.
- Add `tabs` to switch between groups of widgets.
- Add `combo` to select one of several options from a list. The list opens upward near the bottom of the image and scrolls when it does not fit.
- Call the block of `button` after a click.
- Show the edited color next to the sliders of `color_edit`, and call its block with the new channels.
- Show a tooltip only for the widget before it. The last `tooltip` of a frame appeared for every widget, so a program could not use more than one.
- Leave a gap below `plot_lines`, whose lines touched the next widget.
- Show the label of `input_text` and `input_number` to the right of the field. Labels that start with `##` stay hidden.
- Show the label of `plot_lines` to the right of the plot. It was ignored. Start the label with `##` to hide it.
- Stop the mouse wheel on X11 and the middle button from clicking the widget under the pointer.
- Widen buttons, checkboxes, radios, and headers to fit long labels, and place `same_line` after widgets wider than 100 pixels instead of over them.
- Draw translucent window backgrounds faster, which makes a typical frame render several times faster.
- Move between text fields with Tab and Shift-Tab, leave a field with Enter or Escape, and place the cursor by clicking a focused field.
- Keep long text inside its field and scroll it to the cursor, whose position now follows the font.
- Apply characters and editing keys in the order they were typed, and ignore control characters, macOS function-key characters, and shortcuts.
- Call the `input_text` block on every change; only the first change was reported when the returned string was passed back in.
- Type digits from backends that report key names without characters, such as X11 and Wayland.
- Draw windows after the first one, which were clipped to the body of the first window.
- Stop hidden windows, collapsed window bodies, and windows behind another window from taking clicks and scrolling.
- Draw checkbox, radio, and header marks as shapes because the default font has no glyphs for them.
- Place slider labels above their own track instead of over the previous widget, and hide `##` suffixes in all labels.
- Return to the left margin on the line after `same_line`.
- Scale plots whose range is smaller than 1, and skip non-finite plot values.
- Stop `input_number` from swallowing an `ArgumentError` that its block raises.
- Report `wants_mouse?` anywhere over a window. A drag belongs to the side where it started until the button is released, and a click on a list item outside its window no longer reaches the program.
- Add `wants_mouse_at?` to ask about a position before `frame` handles it.
- Add `wants_mouse?` and `wants_keyboard?` to the RBGL attachment.
- Draw tooltips above all windows and size them with the font.
- Render text inside windows about three times faster by compositing only the area of each text.

## [0.1.2] - 2026-09-26

- Reject non-finite UI scales and frame durations.

## [0.1.1] - 2026-09-25

- Prevent installation with unsupported major versions of Tessel or Glyphic.

## [0.1.0] - 2026-09-23

- Initial release.
