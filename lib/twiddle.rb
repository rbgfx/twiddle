# frozen_string_literal: true

require "tessel"
require "glyphic"

require_relative "twiddle/version"

module Twiddle
  class Error < StandardError; end
  DEFAULT_THEME = {
    window: [32, 36, 48, 240], title: [54, 60, 78, 255], text: [235, 238, 245, 255],
    button: [62, 70, 90, 255], button_hover: [78, 92, 120, 255], slider: [90, 96, 110, 255],
    accent: [100, 180, 240, 255], input: [24, 28, 38, 255], progress: [90, 180, 120, 255],
    separator: [100, 105, 120, 255], tooltip: [20, 24, 32, 245], plot: [120, 200, 240, 255],
    progress_background: [60, 64, 75, 255], shade: [0, 0, 0, 130]
  }.transform_values(&:freeze).freeze
  # Dark letters on pale windows, for `theme:`.
  LIGHT_THEME = {
    window: [246, 247, 250, 245], title: [220, 225, 234, 255], text: [28, 34, 46, 255],
    button: [216, 221, 231, 255], button_hover: [192, 206, 230, 255], slider: [176, 184, 198, 255],
    accent: [72, 150, 226, 255], input: [255, 255, 255, 255], progress: [98, 190, 128, 255],
    separator: [188, 194, 206, 255], tooltip: [255, 255, 255, 250], plot: [28, 116, 196, 255],
    progress_background: [216, 221, 231, 255], shade: [40, 46, 60, 90]
  }.transform_values(&:freeze).freeze

  class Input
    SHORTCUT_MODIFIERS = %i[control command meta super].freeze
    DIGIT_NAMES = %w[zero one two three four five six seven eight nine].freeze
    # For events without the name of the button. The left one is 0 on Cocoa and terminals but 1 on X11, Wayland, and
    # the web, so the right button of Cocoa, which is also 1, clicks then. X11 reports wheel steps as buttons 4 to 7.
    CLICK_BUTTONS = [nil, 0, 1].freeze
    SHORTCUTS = { "a" => :select_all, "c" => :copy, "x" => :cut, "v" => :paste, "z" => :undo, "y" => :redo }.freeze
    private_constant :SHORTCUT_MODIFIERS, :DIGIT_NAMES, :CLICK_BUTTONS, :SHORTCUTS

    # keystrokes holds [key, text, modifiers, shortcut] in the order the keys were pressed.
    # Those after a Tab stay for the next frame, which knows the field that they belong to.
    attr_reader :x, :y, :scroll_x, :scroll_y, :chars, :modifiers, :keys_pressed, :keystrokes
    attr_accessor :mouse_down, :mouse_pressed, :mouse_released, :right_pressed

    def initialize
      reset
    end

    def update(events, scale: 1.0)
      @mouse_pressed = @mouse_released = @right_pressed = false
      @scroll_x = @scroll_y = 0
      @chars = +""
      @keys_pressed = []
      events.each do |event|
        @modifiers = modifier_names(event[:modifiers]) if event.key?(:modifiers)
        case event[:type].to_sym
        when :mouse_move then @x, @y = logical_point(event, scale)
        when :mouse_press
          @x, @y = logical_point(event, scale)
          @buttons_down[event[:button]] = true
          @mouse_down = @mouse_pressed = true if left?(event)
          @right_pressed = true if event[:button_name]&.to_sym == :right
        when :mouse_release
          @x, @y = logical_point(event, scale)
          @buttons_down.delete(event[:button])
          @mouse_down, @mouse_released = false, true if left?(event)
        when :scroll then @scroll_x += event[:dx].to_f; @scroll_y += event[:dy].to_f
        when :key_press
          key = event[:key]&.to_s&.to_sym
          @keys_pressed << key if key
          text = event[:char]&.to_s || ascii_for(key) || ""
          @chars << text
          modifiers = modifier_names(event[:modifiers])
          command = (modifiers & SHORTCUT_MODIFIERS).any?
          @keystrokes << [key, command ? "" : printable(text), modifiers, command ? shortcut(key, event[:char]) : nil]
        when :blur then @mouse_down = false; @mouse_released = true; @buttons_down.clear
        end
      end
    end

    def button_down? = @buttons_down.any?

    # macOS reports arrow and function keys as characters from U+F700 to U+F8FF.
    def printable(text, keep = "")
      text.each_char.reject do |character|
        next if keep.include?(character)

        code = character.ord
        code < 32 || code.between?(127, 159) || code.between?(0xF700, 0xF8FF)
      end.join
    end

    private

    def left?(event) = event[:button_name] ? event[:button_name].to_sym == :left : CLICK_BUTTONS.include?(event[:button])

    def logical_point(event, scale)
      [event[:x].to_f / scale, event[:y].to_f / scale]
    end

    def reset
      # Outside of the image, so that no widget looks hovered before the mouse has moved.
      @x = @y = -1
      @mouse_down = @mouse_pressed = @mouse_released = @right_pressed = false
      @scroll_x = @scroll_y = 0
      @chars = +""
      @keys_pressed = []
      @keystrokes = []
      @modifiers = []
      @buttons_down = {}
    end

    # The key names a position, so prefer the letter of the user's keyboard layout.
    def shortcut(key, character)
      letter = character.to_s.match?(/\A[a-z]\z/i) ? character : key
      SHORTCUTS[letter.to_s.downcase]
    end

    def ascii_for(key)
      return unless key

      name = key.to_s.downcase
      character = case name
                  when "space" then " "
                  when /\A[a-z0-9]\z/ then name
                  when *DIGIT_NAMES then DIGIT_NAMES.index(name).to_s
                  end
      return unless character

      @modifiers.include?(:shift) ? character.upcase : character
    end

    # RBGL 1.0.2 and older report a hash of bit masks on Wayland instead of names.
    def modifier_names(modifiers)
      modifiers.is_a?(Hash) ? [] : Array(modifiers).map(&:to_sym)
    end
  end

  class IdStack
    KNOWN_IDS = 20_000
    private_constant :KNOWN_IDS

    def initialize
      @stack = [0xcbf29ce484222325]
      @known = {}
    end

    def push(value)
      @stack << hash(@stack.last, value.to_s)
    end

    def pop
      raise Error, "ID stack is empty" if @stack.length == 1
      @stack.pop
    end

    # The same labels come back in every frame, and the hash of each one allocates many large integers.
    def id(label)
      label = label.to_s
      ids = (@known[@stack.last] ||= {})
      ids[label] ||= begin
        @known = { @stack.last => ids.clear } if @known.sum { |_, labels| labels.length } >= KNOWN_IDS
        hash(@stack.last, label)
      end
    end

    private

    def hash(seed, value)
      value.each_byte.reduce(seed) { |result, byte| ((result ^ byte) * 0x100000001b3) & 0xffffffffffffffff }
    end
  end

  # The text of one field with its cursor, its selection, and the steps that undo takes back.
  # The selection lies between the anchor and the cursor.
  class TextEdit
    HISTORY = 100
    # Chinese and Japanese text has no spaces, so there a word ends where the kind of characters changes.
    WORD = /[\p{Han}々]+|\p{Hiragana}+|[\p{Katakana}ー]+|[[[:alnum:]]\p{M}_&&[^\p{Han}\p{Hiragana}\p{Katakana}ー々]]+/
    # The seconds and the distance within which another click selects more.
    CLICK_TIME = 0.4
    CLICK_DISTANCE = 4
    private_constant :HISTORY, :WORD, :CLICK_TIME, :CLICK_DISTANCE

    attr_reader :value, :cursor, :press
    # goal is the column that Up and Down keep, and shown is the cursor that the scroll position follows.
    # wrap is the width of a text area, and nil in a field.
    attr_accessor :scroll, :goal, :shown, :wrap, :password

    def initialize(value)
      @value = value
      @cursor = value.length
      @scroll = 0
      @anchor = @step = nil
      @past = []
      @future = []
    end

    # Takes over the text of the program while the field has no focus.
    def load(value)
      unless value == @value
        @value = value
        @past.clear
        @future.clear
      end
      @anchor = @step = nil
      @cursor = [@cursor, value.length].min
    end

    # What the field shows, which is as long as the value.
    def masked = @password ? "*" * @value.length : @value

    def selection = [@anchor || @cursor, @cursor].minmax
    def selected? = !@anchor.nil? && @anchor != @cursor
    def selected_text = @value[Range.new(*selection, true)]

    def select(anchor, cursor)
      @step = @goal = nil
      @anchor = anchor&.clamp(0, @value.length)
      @cursor = cursor.clamp(0, @value.length)
    end

    def move(position, extend: false) = select(extend ? @anchor || @cursor : nil, position)
    def select_all = select(0, @value.length)

    # One click places the cursor, two in a row select a word, and three a line. Returns their number.
    def click(position, time, x, y)
      last, last_x, last_y = @clicked
      again = last && time - last <= CLICK_TIME && (x - last_x).abs <= CLICK_DISTANCE && (y - last_y).abs <= CLICK_DISTANCE
      @clicked = [time, x, y]
      @clicks = again ? [@clicks + 1, 3].min : 1
      @press = position
      select(*range_at(position))
      @clicks
    end

    # Selects from the last click to this position, by words or lines after several clicks.
    def drag(position)
      @clicked = nil unless position == @press
      start, now = range_at(@press), range_at(position)
      position < @press ? select(start.last, now.first) : select(start.first, now.last)
    end

    # The start of the word before the cursor (-1), or the end of the one after it (1).
    def word_end(direction)
      return words.map(&:first).select { |first| first < @cursor }.max || 0 if direction.negative?

      words.map(&:last).find { |last| last > @cursor } || @value.length
    end

    # Typing one word is one step. So is deleting several characters in a row.
    def insert(text)
      first, = selection
      next_word = text.match?(/\A\S/) && first.positive? && @value[first - 1].match?(/\s/)
      @step = nil if selected? || next_word
      replace(*selection, text, :insert)
    end

    def paste(text)
      @step = nil
      replace(*selection, text, nil)
    end

    # Deletes the selection, or else the character before (-1) or after (0) the cursor.
    def delete(offset)
      return paste("") if selected?

      first = @cursor + offset
      replace(first, first + 1, "", :delete) if first.between?(0, @value.length - 1)
    end

    # Deletes the selection, or else the text between the cursor and the position.
    def delete_to(position)
      return paste("") if selected?

      @step = nil
      replace(*[position, @cursor].minmax, "", nil)
    end

    def undo = travel(@past, @future)
    def redo = travel(@future, @past)

    # The first and the last position of each line. The block returns the lines of a value that is new.
    def lines
      return [[0, @value.length]] unless @wrap
      return @lines if @wrapped == [@value, @wrap]

      @wrapped = [@value.dup, @wrap]
      @lines = yield
    end

    private

    # The first and the last position of each word. A password shows nothing about its words.
    def words
      return [[0, @value.length]] if @password

      @value.enum_for(:scan, WORD).map { Regexp.last_match.offset(0) }
    end

    # The cursor position, the word, or the text between two line breaks, which is all of it in a field.
    def range_at(position)
      case @clicks
      when 1 then [position, position]
      when 2
        words.find { |first, last| position.between?(first, last - 1) } || words.find { |_, last| position == last } ||
          [position, position + (@value[position] == "\n" ? 0 : 1)]
      else
        first = position.zero? ? 0 : (@value.rindex("\n", position - 1) || -1) + 1
        [first, @value.index("\n", position) || @value.length]
      end
    end

    def replace(first, last, text, step)
      return if first == last && text.empty?

      unless step && step == @step
        @past << [@value, @anchor, @cursor]
        @past.shift if @past.length > HISTORY
      end
      @future.clear
      @value = @value[0, first] + text + @value[last..]
      @cursor = first + text.length
      @anchor = @goal = @clicked = nil
      @step = step
    end

    def travel(from, to)
      return if from.empty?

      to << [@value, @anchor, @cursor]
      @value, @anchor, @cursor = from.pop
      @step = @goal = nil
    end
  end
  private_constant :TextEdit

  class DrawList
    attr_reader :commands

    def initialize(line_height = 0)
      @line_height = line_height
      clear
    end

    def clear
      @commands = []
      @rows = []
    end

    def fill_rect(x, y, width, height, color) = add([:fill_rect, x, y, width, height, color], y, y + height)
    def rect(x, y, width, height, color) = add([:rect, x, y, width, height, color], y, y + height)
    def image(source, x, y, width, height) = add([:image, source, x, y, width, height], y, y + height)
    def line(x1, y1, x2, y2, color) = add([:line, x1, y1, x2, y2, color], *[y1, y2].minmax)

    # Glyphs can extend past their line, so allow one line height on each side.
    def text(value, x, y, color)
      add([:text, value, x, y, color], y - @line_height, y + (value.count("\n") + 2) * @line_height)
    end

    def push_clip(x, y, width, height)
      top, bottom = @rows.last
      @rows << [[y, top || y].max, [y + height, bottom || y + height].min]
      @commands << [:push_clip, x, y, width, height]
    end

    def pop_clip
      @rows.pop
      @commands << [:pop_clip]
    end

    private

    # Leaves out what lies above or below the clip, which is most of a long list in a scrolling window.
    def add(command, top, bottom)
      first, last = @rows.last
      @commands << command unless first && (bottom < first - 1 || top > last + 1)
    end
  end

  class Context
    # Copies between the text fields of one context when the program supplies no clipboard.
    LocalClipboard = Struct.new(:clipboard_text)
    TILE_BYTES = 32 * 4
    COLUMN_GAP = 8
    MINIMUM_WINDOW = [80, 66].freeze
    GRIP = 10
    TOOLTIP_WIDTH = 300
    private_constant :LocalClipboard, :TILE_BYTES, :COLUMN_GAP, :MINIMUM_WINDOW, :GRIP, :TOOLTIP_WIDTH

    attr_reader :input, :draw_list

    def initialize(font: nil, scale: 1.0, debug: false, theme: {}, clipboard: nil)
      @font = font || Glyphic.default
      @scale = Float(scale)
      raise ArgumentError, "scale must be positive and finite" unless @scale.positive? && @scale.finite?
      @debug = debug
      @clipboard = clipboard || LocalClipboard.new
      @theme = DEFAULT_THEME.transform_values(&:dup)
      set_theme(theme)
      @input = Input.new
      @ids = IdStack.new
      # The height of a title, a button, and other rows of one line. It grows with large fonts.
      @row = [22, @font.line_height + 4].max
      @draw_list = DrawList.new(@font.line_height)
      @overlay = DrawList.new(@font.line_height)
      @text_layers = {}
      @windows = {}
      @cursor = [0, 0]
      @hot = @active = nil
      @wants_keyboard = false
      @mouse_owner = nil
      @loose_widgets = []
      @text_edits = {}
      @advances = {}
      @drag_states = {}
      @headers = {}
      @list_scrolls = {}
      @focus = @previous_focus = @focus_step = nil
      @text_fields = []
      @window_drag = nil
      @last_y = nil
      @time = 0.0
      @hover_id = nil
      @hover_since = nil
      @widget_hovered = false
      @used_ids = {}
      @popup = @popup_rect = @view_width = @view_height = nil
      @columns = nil
      @window_order = []
      @window_ranges = []
      @window_interaction_allowed = true
      @modal = @drawn_modal = nil
      @blocked = false
      @disabled = false
    end

    def theme(values = nil, **overrides)
      changes = (values || {}).merge(overrides)
      return @theme.dup if changes.empty?

      set_theme(changes)
      self
    end

    # The place and size of every window, from the back to the front, with String keys as in JSON.
    def layout
      [*(@windows.values - @window_order), *@window_order].to_h do |state|
        [state[:title], { "x" => state[:x], "y" => state[:y], "width" => state[:width], "height" => state[:height], "collapsed" => state[:collapsed] == true }]
      end
    end

    # Moves the windows to the places of a saved layout, also those that are drawn later.
    def layout=(windows)
      places = windows.to_h do |title, place|
        numbers = place.values_at("x", "y", "width", "height")
        raise ArgumentError, "the layout of window #{title.inspect} needs finite numbers for x, y, width, and height" unless numbers.all? { |number| number.is_a?(Numeric) && number.to_f.finite? }

        size = numbers.last(2).zip(MINIMUM_WINDOW).map(&:max)
        [title, { x: numbers[0], y: numbers[1], width: size[0], height: size[1], collapsed: place["collapsed"] == true, restored: true }]
      end
      states = places.map { |title, place| (@windows[title] ||= { title: title, cursor: 0, scroll_y: 0, content_height: 0 }).merge!(place) }
      @window_order = (@window_order - states) + states
    end

    def frame(events: [], delta_time: 1.0 / 60.0)
      delta_time = Float(delta_time)
      raise ArgumentError, "delta_time must be finite and non-negative" unless delta_time.finite? && !delta_time.negative?
      @time += delta_time
      @mouse_owner = nil unless @input.button_down?
      @input.update(events, scale: @scale)
      @active = nil if events.any? { |event| event[:type].to_sym == :blur }
      @previous_focus = @focus
      @focus = nil if @input.mouse_pressed
      @text_fields.clear
      @focus_step = nil
      @draw_list.clear
      @overlay.clear
      @cursor = [0, 0]
      @line_x = 0
      @hot = @last_id = nil
      @widget_hovered = false
      @wants_keyboard = false
      @loose_widgets.clear
      @last_y = nil
      @used_ids.clear
      @window_ranges.clear
      block_all_but(@drawn_modal)
      @popup_rect = @popup && @popup[:rect]
      @popup[:seen] = false if @popup
      yield self
      @popup = nil unless @popup&.fetch(:seen)
      reorder_windows
      @mouse_owner ||= @popup_rect || mouse_over_ui? ? :ui : :program if events.any? { |event| event[:type].to_sym == :mouse_press }
      @draw_list.commands.concat(@overlay.commands)
      @focus_step ? move_focus : @input.keystrokes.clear
      @active = nil if @input.mouse_released
      @window_drag = nil if @input.mouse_released
      @hover_id = @hover_since = nil unless @hot == @hover_id
      @wants_keyboard ||= !@drawn_modal.nil?
      self
    end

    # From the next frame on, everything outside of a modal window ignores the mouse and the keyboard.
    def block_all_but(modal)
      @popup = @focus = @active = @window_drag = nil if modal && !modal.equal?(@modal)
      @modal = modal
      @blocked = !modal.nil?
      @drawn_modal = nil
    end
    private :block_all_but

    # A modal window stays in front of all others, which do not react while it is drawn. It opens in the center.
    # With on_close, the title has a button that calls it. The program then stops drawing the window.
    def window(title, x: nil, y: nil, width: 240, height: 200, modal: false, on_close: nil)
      x ||= modal && @view_width ? [((@view_width - width) / 2).floor, 0].max : 10
      y ||= modal && @view_height ? [((@view_height - height) / 2).floor, 0].max : 10
      state = (@windows[title] ||= { title: title, x: x, y: y, width: width, height: height, cursor: 0, scroll_y: 0, content_height: 0 })
      @window_order << state unless @window_order.include?(state)
      @drawn_modal = state if modal
      keep_title_in_view(state) if @view_width && state.delete(:restored)
      previous_blocked = @blocked
      @blocked = false if state.equal?(@modal)
      command_start = @draw_list.commands.length
      covered = over_popup? || @blocked
      title_hit = point_in_rect?(@input.x, @input.y, [state[:x], state[:y], state[:width], @row])
      close_hit = on_close && point_in_rect?(@input.x, @input.y, [state[:x] + state[:width] - 18, state[:y], 18, @row])
      collapse_x = state[:x] + state[:width] - (on_close ? 36 : 18)
      collapse_hit = !modal && point_in_rect?(@input.x, @input.y, [collapse_x, state[:y], 18, @row])
      if @window_drag == state && (@input.mouse_down || @input.mouse_released)
        horizontal, vertical = @input.x - state[:drag_offset_x], @input.y - state[:drag_offset_y]
        if state[:resizing]
          state[:width], state[:height] = [horizontal, vertical].zip(MINIMUM_WINDOW).map(&:max)
        else
          state[:x], state[:y] = horizontal, vertical
        end
      end
      grip = [state[:x] + state[:width] - GRIP, state[:y] + state[:height] - GRIP, GRIP, GRIP]
      grip_hit = !state[:collapsed] && point_in_rect?(@input.x, @input.y, grip)
      top_at_point = state if state.equal?(@modal)
      top_at_point ||= @window_order.reverse.find do |candidate|
        point_in_rect?(@input.x, @input.y, [candidate[:x], candidate[:y], candidate[:width], visible_height(candidate)])
      end
      if @input.mouse_pressed && !covered && top_at_point.equal?(state)
        @window_order.delete(state)
        @window_order << state
        if close_hit
          on_close.call
        elsif collapse_hit
          state[:collapsed] = !state[:collapsed]
        elsif (title_hit || grip_hit) && @window_drag.nil?
          @window_drag = state
          state[:resizing] = grip_hit
          state[:drag_offset_x] = @input.x - state[grip_hit ? :width : :x]
          state[:drag_offset_y] = @input.y - state[grip_hit ? :height : :y]
        end
      end
      previous_window_interaction = @window_interaction_allowed
      @window_interaction_allowed = top_at_point.nil? || top_at_point.equal?(state)
      body_height = state[:collapsed] ? 0 : [state[:height] - @row, 0].max
      body = [state[:x], state[:y] + @row, state[:width], body_height]
      over_list = Array(state[:lists]).any? { |rectangle| point_in_rect?(@input.x, @input.y, rectangle) }
      state[:lists] = []
      if @input.scroll_y != 0 && !covered && !over_list && @window_interaction_allowed && point_in_rect?(@input.x, @input.y, body)
        max_scroll = [state[:content_height] - body_height, 0].max
        state[:scroll_y] = [[state[:scroll_y] - @input.scroll_y * 20, 0].max, max_scroll].min
      end
      @window_interaction_allowed &&= !grip_hit
      @draw_list.fill_rect(0, 0, @view_width, @view_height, color(:shade)) if modal && @view_width
      @draw_list.fill_rect(state[:x], state[:y], state[:width], visible_height(state), color(:window))
      @draw_list.fill_rect(state[:x], state[:y], state[:width], @row, color(:title))
      text_within(visible_label(title), state[:x] + 8, state[:y] + text_top, modal ? collapse_x + 10 : collapse_x - 4)
      @draw_list.fill_rect(collapse_x + 4, state[:y] + icon_top + 10, 7, 1, color(:text)) unless modal
      @draw_list.fill_rect(collapse_x + 7, state[:y] + icon_top + 7, 1, 7, color(:text)) if state[:collapsed]
      draw_cross(state[:x] + state[:width] - 14, state[:y] + icon_top + 7) if on_close
      previous = @cursor
      previous_last_y = @last_y
      previous_line_x = @line_x
      previous_window = @window
      previous_interaction_clip = @interaction_clip
      previous_columns = @columns
      @columns = nil
      @cursor = [state[:x] + 8, state[:y] + @row + 8]
      @cursor[1] -= state[:scroll_y]
      @line_x = @cursor[0]
      @last_y = nil
      @window = state
      @interaction_clip = body
      @ids.push(title)
      @draw_list.push_clip(*body)
      pushed_clip = true
      unless state[:collapsed]
        (yield self).tap { draw_window_edge(state, body, grip, grip_hit || @window_drag == state && state[:resizing]) }
      end
    ensure
      @draw_list.pop_clip if pushed_clip
      state[:content_height] = [@cursor[1] + state[:scroll_y] - body[1], 0].max if state && @cursor && body
      state[:scroll_y] = [[state[:scroll_y], 0].max, [state[:content_height] - body[3], 0].max].min if state && body
      @ids.pop if pushed_clip
      if command_start
        @window_ranges << [state, @draw_list.commands.slice!(command_start, @draw_list.commands.length - command_start)]
      end
      @blocked = previous_blocked if defined?(previous_blocked) && !previous_blocked.nil?
      @window_interaction_allowed = previous_window_interaction if defined?(previous_window_interaction)
      @cursor = previous if previous
      @line_x = previous_line_x if defined?(previous_line_x)
      @last_y = previous_last_y if defined?(previous_last_y)
      @window = previous_window if defined?(previous_window)
      @interaction_clip = previous_interaction_clip if defined?(previous_interaction_clip)
      @columns = previous_columns if defined?(previous_columns)
    end

    def draw_cross(x, y)
      @draw_list.line(x, y, x + 6, y + 6, color(:text))
      @draw_list.line(x + 6, y, x, y + 6, color(:text))
    end
    private :draw_cross

    # A layout can come from a larger image. The user needs a part of the title to drag the window back.
    def keep_title_in_view(state)
      state[:x] = state[:x].clamp(40 - state[:width], [@view_width - 40, 40 - state[:width]].max)
      state[:y] = state[:y].clamp(0, [@view_height - @row, 0].max)
    end
    private :keep_title_in_view

    # Shows how far the content is scrolled, and where the window can be resized.
    def draw_window_edge(state, body, grip, active)
      content_height = @cursor[1] + state[:scroll_y] - body[1]
      if content_height > body[3]
        track = body[3] - GRIP
        thumb = [track * body[3] / content_height, 8].max
        top = (track - thumb) * [state[:scroll_y].fdiv(content_height - body[3]), 1].min
        @draw_list.fill_rect(body[0] + body[2] - 4, body[1] + top, 3, thumb, color(:slider))
      end
      3.times do |step|
        length = 2 + step * 3
        @draw_list.fill_rect(grip[0] + GRIP - 1 - length, grip[1] + 2 + step * 3, length, 1, color(active ? :text : :slider))
      end
    end
    private :draw_window_edge

    # Text behind the edge of the window is cut off, or continues in the next line with wrap.
    def label(value, wrap: false, color: nil)
      value = wrap ? wrapped(value, content_right - @cursor[0]) : value.to_s
      color &&= Tessel::Color.pack(color).bytes
      color = pale(color) if color && @disabled
      @draw_list.text(value, @cursor[0], @cursor[1], color || self.color(:text))
      advance(@row + 2 + value.count("\n") * @font.line_height, text_width(value))
      nil
    end

    # Draws the widgets of the block paler. They ignore the mouse and the keyboard while the condition is true.
    def disabled(condition = true)
      previous = @disabled
      @disabled ||= condition
      yield self
    ensure
      @disabled = previous
    end

    # With a block, pop_id is not needed.
    def push_id(value)
      @ids.push(value)
      return unless block_given?

      begin
        yield self
      ensure
        pop_id
      end
    end

    def pop_id = @ids.pop

    def button(label, width: nil, height: @row)
      clicked = draw_button(label, width || fitted_width(label, 6, 100), height, 6)
      yield if clicked && block_given?
      clicked
    end

    def draw_button(label, width, height, inset, room: width)
      id = @ids.id(label)
      claim_id(id)
      x, y = @cursor
      hovered = hit?(x, y, width, height)
      mark_hover(id) if hovered
      @active = id if hovered && @input.mouse_pressed
      clicked = @active == id && @input.mouse_released && hovered
      @draw_list.fill_rect(x, y, width, height, hovered ? color(:button_hover) : color(:button))
      text_within(block_given? ? yield : visible_label(label), x + inset, y + text_top(height), x + room)
      advance(height + 2, width)
      clicked
    end
    private :draw_button

    def checkbox(label, value)
      x, y = @cursor
      changed = draw_button("#{label}##checkbox", fitted_width(label, 24, 150), @row, 24)
      value = !value if changed
      y += icon_top
      @draw_list.rect(x + 6, y + 5, 12, 12, color(:text))
      @draw_list.fill_rect(x + 9, y + 8, 6, 6, color(:accent)) if value
      yield(value) if changed && block_given?
      value
    end

    def collapsing_header(label, open: true)
      id = @ids.id("#{label}##header")
      current = @headers.fetch(id, open)
      x, y = @cursor
      if draw_button("#{label}##header", fitted_width(label, 24, 200), @row, 24)
        current = !current
        @headers[id] = current
      end
      draw_arrow(x, y, current)
      yield self if current && block_given?
      current
    end

    def draw_arrow(x, y, open)
      y += icon_top
      4.times do |step|
        length = 7 - step * 2
        if open
          @draw_list.fill_rect(x + 8 + step, y + 9 + step, length, 1, color(:text))
        else
          @draw_list.fill_rect(x + 9 + step, y + 7 + step, 1, length, color(:text))
        end
      end
    end
    private :draw_arrow

    # A row of a tree, and the rows below it in the block. A click opens or closes them, and returns true. Rows in the
    # blocks of different nodes can have the same label.
    def tree_node(label, open: false, selected: false)
      id = @ids.id("#{label}##tree")
      claim_id(id)
      x, y = @cursor
      width = [fitted_width(label, 24, 160), fit(1 << 30)].min
      hovered = hit?(x, y, width, @row)
      mark_hover(id) if hovered
      @active = id if hovered && @input.mouse_pressed
      clicked = @active == id && @input.mouse_released && hovered
      current = block_given? && @headers.fetch(id, open)
      @headers[id] = current = !current if clicked && block_given?
      @draw_list.fill_rect(x, y, width, @row, color(:button_hover)) if hovered
      @draw_list.fill_rect(x, y, 3, @row, color(:accent)) if selected
      draw_arrow(x, y, current) if block_given?
      text_within(visible_label(label), x + 24, y + text_top, x + width)
      advance(@row, width)
      if current
        begin
          push_id(label)
          indent(16)
          yield self
        ensure
          unindent(16)
          pop_id
        end
      end
      clicked
    end

    def radio(label, selected, value)
      x, y = @cursor
      changed = draw_button("#{label}##radio-#{value}", fitted_width(label, 24, 150), @row, 24)
      selected = value if changed
      y += icon_top
      points = [[x + 12, y + 5], [x + 18, y + 11], [x + 12, y + 17], [x + 6, y + 11]]
      points.each_with_index { |point, index| @draw_list.line(*point, *points[index - 1], color(:text)) }
      @draw_list.fill_rect(x + 10, y + 9, 5, 5, color(:accent)) if selected == value
      yield(selected) if changed && block_given?
      selected
    end

    def combo(label, value, options, width: fit(160))
      require_options("combo", options)
      id = @ids.id("#{label}##combo")
      x, y = @cursor
      original = value
      toggled = draw_button("#{label}##combo", width, @row, 6, room: width - 18) { captioned(label, value) }
      4.times { |step| @draw_list.fill_rect(x + width - 14 + step, y + icon_top + 9 + step, 7 - step * 2, 1, color(:text)) }
      index = popup_list(id, options, value, toggled, x, y, width)
      value = options[index] if index
      yield(value) if block_given? && value != original
      value
    end

    # Draws a row of names. Each one opens a list of its options below it. Returns an option in the frame in which the
    # user picks it, and nil in all others.
    def menu(menus)
      ids = menus.keys.map { |name| @ids.id("#{name}##menu") }
      left, top = @cursor
      hovered = false
      cells = menus.keys.zip(ids).map do |name, id|
        x = @cursor[0]
        width = text_width(visible_label(name)) + 16
        draw_button("#{name}##menu", width, @row, 8)
        # The other lists open without a click while one of them is open.
        toggled = @widget_hovered && (@input.mouse_pressed || (@popup && @popup[:id] != id && ids.include?(@popup[:id])))
        hovered ||= @widget_hovered
        @cursor = [x + width, top]
        [id, x, toggled]
      end
      @popup = nil if cells.any? { |id, _, toggled| toggled && @popup && @popup[:id] != id }
      picked = nil
      menus.values.zip(cells) do |options, (id, x, toggled)|
        list_width = options.map { |option| text_width(option) }.max.to_i + 22
        x = [[x, @view_width - list_width].min, 0].max if @view_width
        index = popup_list(id, options, nil, toggled, x, top, list_width)
        picked = options[index] if index
      end
      right = @cursor[0]
      @cursor = [left, top]
      @widget_hovered = hovered
      advance(24, right - left)
      yield(picked) if block_given? && !picked.nil?
      picked
    end

    # Opens a list of options at the pointer when the user presses the right mouse button over the last widget.
    # Returns an option in the frame in which the user picks it, and nil in all others.
    def context_menu(options)
      id = [@last_id, :context_menu]
      opened = @widget_hovered && @input.right_pressed
      @popup = nil if opened
      x, y = @popup && @popup[:id] == id ? @popup[:at] : [@input.x, @input.y - @row]
      width = options.map { |option| text_width(option) }.max.to_i + 22
      left = @view_width ? [[x, @view_width - width].min, 0].max : x
      index = popup_list(id, options, nil, opened, left, y, width)
      @popup[:at] = [x, y] if opened
      return unless index

      yield(options[index]) if block_given?
      options[index]
    end

    # Opens, draws, and closes the list of a button at a position. Returns the index of the option that was pressed.
    def popup_list(id, options, value, toggled, x, y, width)
      if @popup && @popup[:id] == id
        @popup[:seen] = true
        top, rows = option_rows(y, options.length)
        @popup[:scroll] -= @input.scroll_y * 20 if over_popup?
        @popup[:scroll] = @popup[:scroll].clamp(0, (options.length - rows) * @row)
        first = (@popup[:scroll] / @row).floor
        index = over_popup? ? first + ((@input.y - @popup_rect[1]) / @row).floor : nil
        index = nil unless index && index < options.length
        value = options[index] if index && @input.mouse_pressed
        @overlay.push_clip(x, top, width, rows * @row)
        draw_options(@overlay, options, value, index, first, rows, x, top, width)
        @overlay.pop_clip
        @popup[:rect] = [x, top, width, rows * @row]
        @popup = nil if toggled || @input.right_pressed || @input.mouse_pressed && @active != id
        index if @input.mouse_pressed
      elsif toggled
        top, rows = option_rows(y, options.length)
        scroll = ((options.index(value) || 0) - rows + 1) * @row
        @popup = { id: id, rect: [x, top, width, rows * @row], scroll: scroll, seen: true }
        nil
      end
    end
    private :popup_list

    # The list opens upward when more options fit above the button, and shows only the rows that fit.
    def option_rows(y, count)
      return [y + @row, count] unless @view_height

      below = ((@view_height - y) / @row).floor - 1
      above = (y / @row).floor
      upward = count > below && above > below
      rows = [count, [upward ? above : below, 1].max].min
      [upward ? y - rows * @row : y + @row, rows]
    end
    private :option_rows

    def draw_options(list, options, selected, hovered, first, rows, x, y, width)
      list.fill_rect(x, y, width, rows * @row, color(:input))
      options[first, rows].each_with_index do |option, row|
        list.fill_rect(x, y + row * @row, width, @row, color(:button_hover)) if first + row == hovered
        list.fill_rect(x, y + row * @row, 3, @row, color(:accent)) if option == selected
        list.text(option.to_s, x + 8, y + row * @row + text_top, color(:text))
      end
      return if rows >= options.length

      list.fill_rect(x + width - 4, y + first * rows * @row / options.length, 4, [rows * rows * @row / options.length, 4].max, color(:slider))
    end
    private :draw_options

    def list_box(label, value, options, rows: 6, width: fit(160))
      require_options("list_box", options)
      raise ArgumentError, "list box rows must be positive" unless rows.positive?
      original = value
      id = @ids.id("#{label}##list")
      claim_id(id)
      x, y = @cursor
      height = rows * @row
      range = [options.length - rows, 0].max * @row
      scroll = @list_scrolls.fetch(id) { ((options.index(value) || 0) - rows + 1) * @row }
      hovered = hit?(x, y, width, height)
      if hovered
        mark_hover(id)
        scroll -= @input.scroll_y * 20
      end
      @list_scrolls[id] = scroll = scroll.clamp(0, range)
      @window[:lists] << [x, y, width, height] if @window && range.positive?
      first = (scroll / @row).floor
      index = hovered ? first + ((@input.y - y) / @row).floor : nil
      if index && @input.mouse_pressed
        @active = id
        value = options.fetch(index, value)
      end
      @draw_list.push_clip(x, y, width, height)
      draw_options(@draw_list, options, value, index, first, rows, x, y, width)
      @draw_list.pop_clip
      advance_past_caption(label, height + 4, width)
      yield(value) if block_given? && value != original
      value
    end

    def tabs(label, value, options)
      require_options("tabs", options)
      original = value
      value = options.first unless options.include?(value)
      hovered = false
      left, top = @cursor
      right = content_right
      cells = options.map do |option|
        width = text_width(visible_label(option)) + 16
        @cursor = [left, @cursor[1] + @row + 2] if @cursor[0] > left && @cursor[0] + width > right
        x, y = @cursor
        value = option if draw_button("#{option}###{label}-tab", width, @row, 8)
        hovered ||= @widget_hovered
        @cursor = [x + width + 2, y]
        [option, x, y, width]
      end
      @widget_hovered = hovered
      cells.each { |option, x, y, width| @draw_list.fill_rect(x, y + @row - 2, width, 2, color(:accent)) if option == value }
      bottom = @cursor[1] + @row + 6
      @cursor = [left, top]
      advance(bottom - top, cells.map { |_, x, _, width| x + width - left }.max || 0)
      yield(value) if block_given? && value != original
      value
    end

    def slider(label, value, range, width: fit(160), logarithmic: false)
      require_range("slider", range)
      minimum, maximum = range.begin.to_f, range.end.to_f
      raise ArgumentError, "slider range must increase" unless maximum > minimum
      raise ArgumentError, "a logarithmic slider needs a range above 0" if logarithmic && minimum <= 0
      original = value
      integer = value.is_a?(Integer)
      id = @ids.id(label)
      claim_id(id)
      x, y = @cursor
      hovered = hit?(x, y, width, track_top + 6)
      mark_hover(id) if hovered
      numeric_label = "#{label}##number"
      direct_input = @focus == @ids.id(numeric_label) || hovered && @input.mouse_pressed && @input.modifiers.any? { |modifier| %i[control command].include?(modifier) }
      if direct_input
        return input_number(numeric_label, value, range: range, width: width) { |changed| yield(changed) if block_given? }
      end
      if hovered && @input.mouse_pressed
        @active = id
      end
      if @active == id && @input.mouse_down
        position = [[@input.x - x, 0].max, width].min.to_f / width
        value = logarithmic ? minimum * (maximum / minimum)**position : minimum + position * (maximum - minimum)
      end
      value = [[value.to_f, minimum].max, maximum].min
      value = value.round if integer
      caption = captioned(label, value.round(decimals(logarithmic ? value : maximum - minimum)))
      text(caption, x, y)
      @draw_list.fill_rect(x, y + track_top, width, 4, color(:slider))
      @draw_list.fill_rect(x, y + track_top, ((logarithmic ? [Math.log(value / minimum, maximum / minimum), 0].max : (value - minimum) / (maximum - minimum)) * width).round, 4, color(:accent))
      advance(track_top + 12, [width, text_width(caption)].max)
      yield(value) if block_given? && value != original
      value
    end

    # Two handles on one rail. A handle that is dragged past the other one takes its place.
    def range_slider(label, value, range, width: fit(160))
      require_range("range_slider", range)
      minimum, maximum = range.begin.to_f, range.end.to_f
      raise ArgumentError, "slider range must increase" unless maximum > minimum
      original = [value.begin, value.end]
      id = @ids.id(label)
      claim_id(id)
      x, y = @cursor
      hovered = hit?(x, y, width, track_top + 6)
      mark_hover(id) if hovered
      ends = original.map { |number| number.to_f.clamp(minimum, maximum) }
      offsets = ends.map { |number| (number - minimum) / (maximum - minimum) * width }
      if hovered && @input.mouse_pressed
        @active = id
        @range_handle = @input.x - x < offsets.sum / 2 ? 0 : 1
      end
      if @active == id && @input.mouse_down
        ends[@range_handle] = minimum + (@input.x - x).clamp(0, width).to_f / width * (maximum - minimum)
        if ends[0] > ends[1]
          ends.reverse!
          @range_handle = 1 - @range_handle
        end
        offsets = ends.map { |number| (number - minimum) / (maximum - minimum) * width }
      end
      ends = ends.map(&:round) if original.all?(Integer)
      caption = captioned(label, ends.map { |number| number.round(decimals(maximum - minimum)) }.join(" - "))
      text(caption, x, y)
      left, right = offsets.map(&:round)
      @draw_list.fill_rect(x, y + track_top, width, 4, color(:slider))
      @draw_list.fill_rect(x + left, y + track_top, right - left, 4, color(:accent))
      [left, right].each { |offset| @draw_list.fill_rect(x + offset - 1, y + track_top - 2, 3, 8, color(:text)) }
      advance(track_top + 12, [width, text_width(caption)].max)
      value = Range.new(*ends)
      yield(value) if block_given? && ends != original
      value
    end

    def input_number(label, value, range:, step: nil, width: fit(180))
      require_range("input_number", range)
      original = value
      raise ArgumentError, "numeric input range must increase" unless range.end > range.begin
      raise ArgumentError, "numeric input step must be positive" if step && step.to_f <= 0
      parsed = Float(input_text(label, value, width: width), exception: false)
      return original unless parsed&.finite?

      # 23 * 0.05 is 1.1500000000000001, so multiply the decimal digits of the step.
      parsed = ((parsed / step).round * Rational(step.to_s)).to_f if step
      parsed = [[parsed, range.begin.to_f].max, range.end.to_f].min
      parsed = parsed.round if value.is_a?(Integer)
      yield(parsed) if block_given? && parsed != original
      parsed
    end

    def drag(label, value, speed: 1.0, range: nil, width: fit(160))
      id = @ids.id(label)
      claim_id(id)
      x, y = @cursor
      state = (@drag_states[id] ||= {})
      hovered = hit?(x, y, width, @row - 4)
      mark_hover(id) if hovered
      if hovered && @input.mouse_pressed
        @active = id
        state[:start_x] = @input.x
        state[:start_value] = value.to_f
      end
      if @active == id && @input.mouse_down
        value = state[:start_value] + (@input.x - state[:start_x]) * speed.to_f
      end
      if range
        value = [[value.to_f, range.begin.to_f].max, range.end.to_f].min
      end
      caption = captioned(label, value.round(decimals(speed * 100)))
      text(caption, x, y)
      advance(@row + 2, [width, text_width(caption)].max)
      yield(value) if block_given? && value != state.fetch(:last_value, value)
      state[:last_value] = value
      value
    end

    def color_edit(label, value, alpha: value.length == 4, width: fit(160, 30))
      expected = alpha ? 4 : 3
      raise ArgumentError, "color must have #{expected} channels" unless value.length == expected
      channels = value.dup
      x, y = @cursor
      hovered = false
      names = alpha ? %w[R G B A] : %w[R G B]
      names.each_with_index do |name, index|
        channels[index] = slider("#{visible_label(label)} #{name}###{label}-#{name}", channels[index], 0..255, width: width)
        hovered ||= @widget_hovered
      end
      @widget_hovered = hovered
      @draw_list.fill_rect(x + width + 8, y, 22, expected * (track_top + 12) - 8, [*channels, 255].first(4).map(&:round))
      @last_width = [@last_width, width + 30].max
      yield(channels) if block_given? && channels != value
      channels
    end

    # The hint appears while the field is empty. A password shows a star for each character and cannot be copied.
    def input_text(label, value, width: fit(180), hint: nil, password: false, &block)
      text_widget(label, value, width, @row, @row - 6, hint: hint, password: password, &block)
    end

    # Edits text of several lines, and wraps the ones that are wider than the area.
    def text_area(label, value, rows: 6, width: fit(180), hint: nil, &block)
      raise ArgumentError, "text area rows must be positive" unless rows.positive?

      line_height = @font.line_height + 4
      text_widget(label, value, width, rows * line_height + 8, line_height, wrap: [width - 12, 1].max, hint: hint, &block)
    end

    def text_widget(label, value, width, height, line_height, wrap: nil, hint: nil, password: false)
      id = @ids.id(label)
      claim_id(id)
      x, y = @cursor
      original = value.to_s
      edit = (@text_edits[id] ||= TextEdit.new(original))
      edit.load(original) unless @focus == id
      edit.wrap = wrap
      edit.password = password
      @text_fields << id unless @disabled || @blocked
      hovered = hit?(x, y, width, height)
      mark_hover(id) if hovered
      if hovered && @input.mouse_pressed
        @focus = @active = id
        clicks = edit.click(position_at(edit, x, y, line_height), @time, @input.x, @input.y)
        edit.move(edit.value.length) if clicks == 1 && !wrap && @previous_focus != id
      elsif @focus == id && @active == id
        position = position_at(edit, x, y, line_height)
        edit.drag(position) if position != edit.press || edit.selected?
      end
      if @focus == id
        @wants_keyboard = true
        while (key, text, modifiers, shortcut = @input.keystrokes.shift)
          edit_text(edit, key, text, modifiers, shortcut, height / line_height)
          break unless @focus == id && @focus_step.nil?
        end
      end
      @draw_list.fill_rect(x, y, width, height, color(:input))
      @draw_list.push_clip(x, y, width, height)
      focused = @focus == id
      wrap ? scroll_area(edit, x, y, width, height, line_height, hovered, focused) : scroll_field(edit, width - 8, focused)
      draw_hint(hint.to_s, x, y, line_height, wrap) if hint && edit.value.empty?
      draw_lines(edit, x, y, height, line_height, focused)
      @draw_list.pop_clip
      advance_past_caption(label, height + 4, width)
      yield(edit.value) if block_given? && edit.value != original
      edit.value
    end
    private :text_widget

    def progress_bar(value, width: fit(160))
      value = [[value.to_f, 0].max, 1].min
      x, y = @cursor
      @draw_list.fill_rect(x, y, width, 8, color(:progress_background))
      @draw_list.fill_rect(x, y, (width * value).round, 8, color(:progress))
      advance(16, width)
    end

    # Draws a Tessel::Image, no wider than its window. A width or height alone keeps the proportions.
    def image(source, width: nil, height: nil)
      raise TypeError, "image needs a Tessel::Image, got #{source.class}" unless source.is_a?(Tessel::Image)
      raise ArgumentError, "width and height must be positive" unless [width, height].compact.all?(&:positive?)
      return if source.width.zero? || source.height.zero?

      ratio = source.width.fdiv(source.height)
      width ||= height ? height * ratio : [[source.width, content_right - @cursor[0]].min, 1].max
      height ||= width / ratio
      width, height = [width, height].map { |size| [size.round, 1].max }
      @draw_list.image(source, *@cursor, width, height)
      advance(height + 8, width)
      nil
    end

    def separator
      x, y = @cursor
      @draw_list.line(x, y, x + 200, y, color(:separator))
      advance(8)
    end

    def tooltip(value, delay: 0.5)
      delay = Float(delay)
      raise ArgumentError, "tooltip delay must not be negative" if delay.negative?
      return false unless @widget_hovered && @hover_id == @hot && @time - @hover_since >= delay

      draw_tooltip(value)
      true
    end

    def draw_tooltip(value)
      value = wrapped(value, [TOOLTIP_WIDTH, (@view_width || Float::INFINITY) - 12].min)
      width = text_width(value) + 12
      height = [20, @font.line_height + 8].max + value.count("\n") * @font.line_height
      x = @input.x + 8
      y = @input.y + 8
      x = [@view_width - width, 0].max if @view_width && x + width > @view_width
      # Above the pointer, which would cover the text.
      y = [@input.y - height - 4, 0].max if @view_height && y + height > @view_height
      @overlay.fill_rect(x, y, width, height, color(:tooltip))
      @overlay.text(value, x + 6, y + 4, color(:text))
    end
    private :draw_tooltip

    def same_line(x = nil)
      @cursor[1] = @last_y if @last_y
      @cursor[0] = x || (@last_x || @cursor[0]) + [(@last_width || 0) + 10, 110].max
    end

    # Places widgets side by side in rows. Pass the number of equal columns, or the width of each one. A nil width takes
    # an equal share of the space that is left.
    def columns(widths)
      widths = Array.new(widths) if widths.is_a?(Integer)
      raise ArgumentError, "columns need positive widths" if widths.empty? || !widths.all? { |width| width.nil? || width.positive? }

      left, top = @cursor
      shared = widths.count(nil)
      free = content_right - left - (widths.length - 1) * COLUMN_GAP - widths.compact.sum
      raise ArgumentError, "columns without a width need a window" if shared.positive? && free.infinite?

      right = left
      cells = widths.map do |width|
        x = right
        width ||= [(free / shared).floor, 1].max
        right += width + COLUMN_GAP
        [x, width]
      end
      previous = [@columns, @interaction_clip, @line_x]
      @columns = { cells: cells, index: 0, top: top, bottom: top, clip: @interaction_clip || [0, 0, 1 << 30, 1 << 30] }
      enter_column
      yield self
    ensure
      if previous
        leave_column
        bottom = @columns[:bottom]
        @columns, @interaction_clip, @line_x = previous
        @cursor = [left, top]
        advance(bottom - top, right - COLUMN_GAP - left)
      end
    end

    # Continues in the next column, or below the tallest cell of the row after the last one.
    def next_column
      raise Error, "next_column requires columns" unless @columns

      leave_column
      @columns[:index] = (@columns[:index] + 1) % @columns[:cells].length
      @columns[:top] = @columns[:bottom] if @columns[:index].zero?
      enter_column
    end

    def spacing(amount = 8)
      advance(amount)
    end

    # With a block, unindent is not needed.
    def indent(amount = 20)
      @cursor[0] += amount
      @line_x += amount
      return unless block_given?

      begin
        yield self
      ensure
        unindent(amount)
      end
    end

    def unindent(amount = 20)
      @cursor[0] -= amount
      @line_x -= amount
    end

    def plot_lines(label, values, height: 40, width: fit(160), minimum: nil, maximum: nil)
      finite = values.select { |value| value.to_f.finite? }
      return advance_past_caption(label, height + 4, width) if finite.empty?
      x, y = @cursor
      minimum ||= finite.min
      maximum ||= finite.max
      raise ArgumentError, "plot range must not descend" if maximum < minimum
      span = maximum == minimum ? 1 : maximum - minimum
      values.each_cons(2).with_index do |(left, right), index|
        next unless left.to_f.finite? && right.to_f.finite?

        x1 = x + index * width / [values.length - 1, 1].max
        x2 = x + (index + 1) * width / [values.length - 1, 1].max
        left_ratio = [[(left - minimum).to_f / span, 0].max, 1].min
        right_ratio = [[(right - minimum).to_f / span, 0].max, 1].min
        y1 = y + height - left_ratio * height
        y2 = y + height - right_ratio * height
        @draw_list.line(x1, y1, x2, y2, color(:plot))
      end
      if hit?(x, y, width, height)
        index = ((@input.x - x) * (values.length - 1).fdiv(width)).round
        value = values[index]
        if value.to_f.finite?
          dot_y = y + height - ((value - minimum).to_f / span).clamp(0, 1) * height
          @draw_list.fill_rect(x + index * width / [values.length - 1, 1].max - 2, dot_y.round - 2, 5, 5, color(:text))
          draw_tooltip(plotted(value, span))
        end
      end
      advance_past_caption(label, height + 4, width)
    end

    # The bars start at zero, or at the limit that is closer to it.
    def plot_bars(label, values, height: 40, width: fit(160), minimum: nil, maximum: nil)
      finite = values.select { |value| value.to_f.finite? }
      minimum ||= [0, *finite].min
      maximum ||= [0, *finite].max
      raise ArgumentError, "plot range must not descend" if maximum < minimum

      x, y = @cursor
      span = maximum == minimum ? 1 : maximum - minimum
      row = ->(value) { y + height - ((value.clamp(minimum, maximum) - minimum).to_f / span * height).round }
      base = row.call(0)
      gap = width / [values.length, 1].max >= 3 ? 1 : 0
      hovered = (@input.x - x).to_i * values.length / width if hit?(x, y, width, height)
      values.each_with_index do |value, index|
        next unless value.to_f.finite?

        left, right = [index, index + 1].map { |edge| x + edge * width / values.length }
        top, bottom = [base, row.call(value)].minmax
        @draw_list.fill_rect(left, top, [right - left - gap, 1].max, bottom - top, color(index == hovered ? :text : :plot)) if bottom > top
        draw_tooltip(plotted(value, span)) if index == hovered
      end
      advance_past_caption(label, height + 4, width)
    end

    def render(image)
      @view_width = image.width / @scale
      @view_height = image.height / @scale
      if @scale != 1.0
        logical = Tessel::Image.new((image.width / @scale).ceil, (image.height / @scale).ceil)
        render_commands(logical)
        image.blit(logical.scale_nearest(image.width, image.height), 0, 0, blend: :alpha)
        return image
      end
      render_commands(image)
    end

    def render_commands(image)
      clips = []
      clip = nil
      @previous_text_layers = @text_layers
      @text_layers = {}
      @draw_list.commands.each do |command|
        case command[0]
        when :fill_rect then fill(image, *command[1, 4], command[5], clip)
        when :rect
          x, y, width, height, color = command[1..]
          fill(image, x, y, width, 1, color, clip)
          fill(image, x, y + height - 1, width, 1, color, clip)
          fill(image, x, y, 1, height, color, clip)
          fill(image, x + width - 1, y, 1, height, color, clip)
        when :line
          x1, y1, x2, y2, color = command[1..]
          x1, y1, x2, y2 = [x1, y1, x2, y2].map(&:round)
          dx = (x2 - x1).abs
          dy = -(y2 - y1).abs
          sx = x1 < x2 ? 1 : -1
          sy = y1 < y2 ? 1 : -1
          error = dx + dy
          loop do
            image[x1, y1] = color if point_in_rect?(x1, y1, clip)
            break if x1 == x2 && y1 == y2
            twice = error * 2
            if twice >= dy then error += dy; x1 += sx end
            if twice <= dx then error += dx; y1 += sy end
          end
        when :image
          source, *rectangle = command[1..]
          draw_image(image, source, rectangle.map(&:round), clip)
        when :text
          draw_text(image, command[1], command[2], command[3], command[4], clip)
        when :push_clip
          clips << clip
          clip = intersect_clip(clip, command[1, 4])
        when :pop_clip
          clip = clips.pop
        end
      end
      image
    end

    # A drag belongs to the side where it started until every button is released.
    def wants_mouse? = @mouse_owner ? @mouse_owner == :ui : mouse_over_ui?

    # Reports whether a press at this position of the image would belong to the widgets of the last frame.
    def wants_mouse_at?(x, y) = over_ui?(x / @scale, y / @scale)
    def wants_keyboard? = @wants_keyboard

    private

    def text(value, x, y)
      @draw_list.text(value.to_s, x, y, color(:text))
    end

    # Without a selection, copy and cut take the whole field, which holds one short value, but nothing from a text area.
    # Cuts off the part of a line behind the right edge.
    def text_within(value, x, y, right)
      width, height = @font.measure(value)
      return text(value, x, y) if x + width <= right

      @draw_list.push_clip(x, y, [right - x, 0].max, height)
      text(value, x, y)
      @draw_list.pop_clip
    end

    def edit_text(edit, key, text, modifiers, shortcut, page)
      extend = modifiers.include?(:shift)
      key = { left: :right, right: :left }.fetch(key, key) if leftward?(edit.masked[Range.new(*lines_of(edit)[line_of(edit)], true)])
      case shortcut
      when :select_all then return edit.select_all
      when :undo then return extend ? edit.redo : edit.undo
      when :redo then return edit.redo
      when :copy, :cut
        return if edit.password

        copied = edit.selected? || edit.wrap ? edit.selected_text : edit.value
        return if copied.empty?

        @clipboard.clipboard_text = copied
        return if shortcut == :copy

        edit.select_all unless edit.selected?
        return edit.paste("")
      when :paste
        pasted = @clipboard.clipboard_text.to_s.scrub("").gsub(/\r\n?/, "\n")
        pasted = @input.printable(pasted, edit.wrap ? "\n\t" : "")
        return pasted.empty? ? nil : edit.paste(pasted)
      end
      return edit.insert("\n") if key == :enter && edit.wrap

      edit.move(edit.cursor) if %i[enter escape tab].include?(key)
      return if edit_words(edit, key, modifiers, extend)

      first, last = edit.selection
      stepping = extend || !edit.selected?
      case key
      when :left then edit.move(stepping ? edit.cursor - 1 : first, extend: extend)
      when :right then edit.move(stepping ? edit.cursor + 1 : last, extend: extend)
      when :up then move_line(edit, -1, extend)
      when :down then move_line(edit, 1, extend)
      when :page_up then move_line(edit, -page, extend)
      when :page_down then move_line(edit, page, extend)
      when :home then edit.move(lines_of(edit)[line_of(edit)].first, extend: extend)
      when :end then edit.move(line_end(edit, line_of(edit)), extend: extend)
      when :backspace then edit.delete(-1)
      when :delete then edit.delete(0)
      when :enter, :escape then @focus = nil
      when :tab then @focus_step = extend ? -1 : 1
      else edit.insert(text) unless text.empty?
      end
    end

    # Option, or Control outside of macOS, moves and deletes by words, and Command by lines. Returns whether the key does that.
    def edit_words(edit, key, modifiers, extend)
      direction = { left: -1, backspace: -1, right: 1, delete: 1 }[key]
      return unless direction

      position = if modifiers.intersect?(%i[alt option control]) then edit.word_end(direction)
                 elsif modifiers.intersect?(%i[command meta super])
                   direction.negative? ? lines_of(edit)[line_of(edit)].first : line_end(edit, line_of(edit))
                 end
      return unless position

      %i[left right].include?(key) ? edit.move(position, extend: extend) : edit.delete_to(position)
      true
    end

    def move_line(edit, distance, extend)
      return unless edit.wrap

      lines = lines_of(edit)
      line = line_of(edit)
      goal = edit.goal || offset_of(edit.value[Range.new(*lines[line], true)], edit.cursor - lines[line].first)
      target = line + distance
      target = target.clamp(0, lines.length - 1) if distance.abs > 1
      position = if target.negative? then 0
                 elsif target >= lines.length then edit.value.length
                 else position_in(edit, target, goal)
                 end
      edit.move(position, extend: extend)
      edit.goal = goal
    end

    def lines_of(edit) = edit.lines { wrapped_lines(edit.value, edit.wrap) }
    def line_of(edit) = lines_of(edit).rindex { |first, _| first <= edit.cursor }

    # A line that continues in the next one ends before its last character, because the position after it is in the next.
    def line_end(edit, line)
      lines = lines_of(edit)
      last = lines[line].last
      lines[line + 1]&.first == last ? last - 1 : last
    end

    def position_in(edit, line, offset)
      first = lines_of(edit)[line].first
      first + column_at(edit.masked[first...line_end(edit, line)], offset)
    end

    # Returns the position in the text that is nearest to the mouse.
    def position_at(edit, x, y, line_height)
      offset = @input.x - x - 4
      return position_in(edit, 0, offset + edit.scroll) unless edit.wrap

      line = ((@input.y - y - 4 + edit.scroll) / line_height).floor
      position_in(edit, line.clamp(0, lines_of(edit).length - 1), offset)
    end

    def wrapped_lines(value, limit)
      start = 0
      (value.empty? ? [""] : value.split("\n", -1)).flat_map do |paragraph|
        lines = [0, *line_breaks(paragraph, limit), paragraph.length].each_cons(2).map { |first, last| [start + first, start + last] }
        start += paragraph.length + 1
        lines
      end
    end

    def wrapped(value, limit) = Glyphic::Layout.lines(value, @font, width: limit, wrap: :break_word).join("\n")

    # Breaks before the word that does not fit, or inside of it if it is wider than a line. Spaces may hang over the edge.
    def line_breaks(paragraph, limit)
      breaks = []
      start = word = width = word_width = 0
      places = break_places(paragraph)
      paragraph.each_char.with_index do |character, index|
        word, word_width = index, 0 if places[index]
        advance = @advances[character] ||= text_width(character)
        space = character == " " || character == "\t"
        while !space && width + advance > limit && index > start
          if word > start
            start = word
            width = word_width
          else
            start = word = index
            width = word_width = 0
          end
          breaks << start
        end
        width += advance
        word_width += advance
        word, word_width = index + 1, 0 if space
      end
      breaks
    end

    # Where Chinese and Japanese text can break without a space. Glyphic knows the rules, and in no width at all it breaks at every place.
    def break_places(paragraph)
      return {} if paragraph.ascii_only?

      # Glyphic would join Arabic letters to fewer characters.
      characters = paragraph.gsub(/[\p{Arabic}\p{Hebrew}]/, "a").chars
      place = 0
      Glyphic::Layout.lines(characters.join, @font, width: 0, wrap: :word).reject(&:empty?).to_h do |part|
        place += 1 until place >= characters.length || characters[place] == part[0]
        first = place
        place += part.length
        [first, true]
      end
    end

    def scroll_field(edit, width, focused)
      return edit.scroll = 0 unless focused

      cursor_x = offset_of(edit.masked, edit.cursor)
      edit.scroll = [[edit.scroll, cursor_x - width].max, cursor_x].min
    end

    # Follows the cursor when it moves. The wheel can scroll away from it.
    def scroll_area(edit, x, y, width, height, line_height, hovered, focused)
      edit.scroll -= (@input.scroll_y * 20).round if hovered
      if focused && edit.shown != edit.cursor
        edit.shown = edit.cursor
        top = line_of(edit) * line_height
        edit.scroll = edit.scroll.clamp(top + line_height + 8 - height, top)
      end
      content = lines_of(edit).length * line_height + 8
      edit.scroll = edit.scroll.clamp(0, [content - height, 0].max)
      return if content <= height

      @window[:lists] << [x, y, width, height] if @window
      @draw_list.fill_rect(x + width - 4, y + edit.scroll * height / content, 4, [height * height / content, 4].max, color(:slider))
    end

    def draw_hint(hint, x, y, line_height, wrap)
      lines = wrap ? wrapped(hint, wrap).lines(chomp: true) : [hint]
      lines.each_with_index { |line, index| @draw_list.text(line, x + 4, y + (wrap ? 5 + index * line_height : text_top), pale(color(:text))) }
    end

    def draw_lines(edit, x, y, height, line_height, focused)
      left, top = edit.wrap ? [x + 4, y + 5 - edit.scroll] : [x + 4 - edit.scroll, y + 5]
      lines = lines_of(edit)
      cursor_line = line_of(edit) if focused
      selected = edit.selection if edit.selected?
      visible = edit.wrap ? (edit.scroll / line_height).floor..((edit.scroll + height) / line_height).floor : 0..0
      lines[visible].each.with_index(visible.begin) do |(first, last), index|
        line_top = top + index * line_height
        line = edit.masked[first...last]
        if selected && selected[0] <= last && selected[1] > first
          from, to = selected.map { |position| offset_of(line, position.clamp(first, last) - first) }.minmax
          to += 4 if selected[1] > last && lines[index + 1]&.first != last
          @draw_list.fill_rect(left + from, line_top - 2, to - from, line_height, color(:button_hover))
        end
        text(line, left, edit.wrap ? line_top : y + text_top)
        next unless index == cursor_line

        cursor_x = left + offset_of(line, edit.cursor - first)
        @draw_list.line(cursor_x, line_top - 1, cursor_x, line_top + line_height - 2, color(:text))
      end
    end

    # Arabic and Hebrew run to the left. A line that has other letters or numbers as well is measured as if all of it ran to the right.
    def leftward?(text)
      !text.ascii_only? && text.match?(/[\p{Arabic}\p{Hebrew}]/) && !text.match?(/[\p{L}\p{N}&&[^\p{Arabic}\p{Hebrew}]]/) && Glyphic.const_defined?(:RightToLeft)
    end

    # The distance of a position in the text from its left end.
    def offset_of(text, length)
      width = text_width(text[0, length])
      leftward?(text) ? text_width(text) - width : width
    end

    # Returns the position between two characters that is nearest to this distance from the left end of the text.
    def column_at(text, offset)
      offset = text_width(text) - offset if leftward?(text)
      after = (0..text.length).bsearch { |length| text_width(text[0, length]) >= offset } || text.length
      return after if after.zero? || text_width(text[0, after]) - offset < offset - text_width(text[0, after - 1])

      after - 1
    end

    def move_focus
      index = @text_fields.index(@focus) or return

      @focus = @text_fields[(index + @focus_step) % @text_fields.length]
      edit = @text_edits[@focus]
      edit.move(edit.value.length)
    end

    def enter_column
      x, width = @columns[:cells][@columns[:index]]
      @cursor = [x, @columns[:top]]
      @line_x = x
      @last_y = nil
      _, y, _, height = @columns[:clip]
      @interaction_clip = intersect_clip(@columns[:clip], [x, y, width, height])
      @draw_list.push_clip(*@interaction_clip)
    end

    def leave_column
      @draw_list.pop_clip
      @columns[:bottom] = [@columns[:bottom], @cursor[1]].max
    end

    def content_right
      return @columns[:cells][@columns[:index]].sum if @columns

      @window ? @window[:x] + @window[:width] - 8 : Float::INFINITY
    end

    # Narrows the default width of a widget to its column or window, and leaves room for what the widget draws beside it.
    def fit(width, beside = 0) = [[width, content_right - @cursor[0] - beside].min, 1].max

    # Three decimals, or as many as show three digits of a smaller size.
    def decimals(size) = size.zero? ? 3 : [3, 2 - Math.log10(size.abs).floor].max

    def plotted(value, span) = (value.is_a?(Integer) ? value : value.to_f.round(decimals(span))).to_s

    def captioned(label, value)
      caption = visible_label(label)
      caption.empty? ? value.to_s : "#{caption}: #{value}"
    end

    def visible_label(label)
      label.to_s.split("##", 2).first.to_s
    end

    # Where text starts in a row, so that its capital letters are in the middle.
    def text_top(height = @row)
      capital = @font.glyph("H").bearing_y
      ((height - capital) / 2 - (@font.ascent - capital)).floor
    end

    # Boxes and arrows keep their size, and move to the middle of a high row.
    def icon_top = (@row - 22) / 2

    # The bar of a slider is below its caption.
    def track_top = [12, @font.line_height].max

    def fitted_width(label, inset, minimum)
      [minimum, inset + text_width(visible_label(label)) + 6].max
    end

    def text_width(value)
      @font.measure(value.to_s).first
    end

    def draw_image(image, source, rectangle, clip)
      left, top, width, height = clipped(rectangle, clip)
      return unless left

      x, y, full_width, full_height = rectangle
      source = source.scale_nearest(full_width, full_height) unless source.width == full_width && source.height == full_height
      image.blit(source, left, top, sx: left - x, sy: top - y, w: width, h: height, blend: :alpha)
    end

    def fill(image, x, y, width, height, color, clip)
      rectangle = clipped([x, y, width, height], clip)
      return unless rectangle

      return if color.is_a?(Array) && color.fetch(3, 255) < 255 && blend_repeated_colors(image, rectangle, color)

      image.fill_rect(*rectangle, color, blend: color.is_a?(String) ? :copy : :alpha)
    end

    # A window usually covers few distinct tiles and colors, so blend each of them once instead of every pixel.
    def blend_repeated_colors(image, rectangle, color)
      x, y, width, height = clipped(rectangle, [0, 0, image.width, image.height])
      return true unless x

      count, rest = (width * height * 4).divmod(TILE_BYTES)
      tiles = image.crop(x, y, width, height).bytes.unpack("a#{TILE_BYTES}" * count + "a#{rest}")
      distinct_tiles = tiles.uniq
      pixels = distinct_tiles.join.unpack("N*")
      colors = pixels.uniq
      return if colors.length * 4 > width * height

      blended = Tessel::Image.from_rgba(colors.length, 1, colors.pack("N*")).fill_rect(0, 0, colors.length, 1, color, blend: :alpha)
      results = colors.zip(blended.bytes.unpack("N*")).to_h
      blended_bytes = pixels.map(&results).pack("N*")
      offset = 0
      blended_tiles = distinct_tiles.to_h do |tile|
        start = offset
        offset += tile.bytesize
        [tile, blended_bytes.byteslice(start, tile.bytesize)]
      end
      image.blit(Tessel::Image.from_rgba(width, height, tiles.map(&blended_tiles).join), x, y, blend: :copy)
    end

    def draw_text(image, value, x, y, color, clip)
      return unless @font
      return @font.draw(image, x, y, value, color: color) unless clip

      x, y = Integer(x), Integer(y)
      visible = clipped(clip, [0, 0, image.width, image.height])
      rectangle = visible && clipped(text_bounds(value, x, y), visible)
      return unless rectangle

      layer, left, top = text_layer(value, x - rectangle[0], y - rectangle[1], *rectangle.last(2), color)
      image.blit(layer, rectangle[0] + left, rectangle[1] + top, blend: :alpha)
    end

    # Most text stays the same from one frame to the next, so reuse what the previous frame drew.
    def text_layer(value, x, y, width, height, color)
      key = [-value, x, y, width, height, color]
      @text_layers[key] ||= @previous_text_layers[key] || trim(Tessel::Image.new(width, height).tap { |layer| @font.draw(layer, x, y, value, color: color) })
    end

    # Cuts off the transparent margins, which cost as much to blend as the text. Returns the image and its offset.
    def trim(layer)
      rows = layer.bytes.unpack("a#{layer.width * 4}" * layer.height)
      blank = "\0".b * (layer.width * 4)
      drawn = rows.each_index.reject { |row| rows[row] == blank }
      return [layer, 0, 0] if drawn.empty?

      top, bottom = drawn.minmax
      left = drawn.map { |row| rows[row].index(/[^\0]/n) / 4 }.min
      right = drawn.map { |row| rows[row].rindex(/[^\0]/n) / 4 }.max
      [layer.crop(left, top, right - left + 1, bottom - top + 1), left, top]
    end

    # Glyphs can extend past their advance, so allow one line height on each side.
    def text_bounds(value, x, y)
      width, height = @font.measure(value)
      margin = @font.line_height
      [x - margin, y - margin, width + margin * 2, height + margin * 2]
    end

    def advance(amount = 24, width = 0)
      @last_x, @last_y = @cursor
      @last_width = width
      @cursor = [@line_x, @cursor[1] + amount]
    end

    # Shows the label to the right of a widget that has no room for it inside.
    def advance_past_caption(label, height, width)
      caption = visible_label(label)
      text(caption, @cursor[0] + width + 8, @cursor[1] + text_top) unless caption.empty?
      advance(height, caption.empty? ? width : width + 8 + text_width(caption))
    end

    def over_popup?
      !@popup_rect.nil? && point_in_rect?(@input.x, @input.y, @popup_rect)
    end

    def mouse_over_ui? = !@active.nil? || over_ui?(@input.x, @input.y)

    def over_ui?(x, y)
      return true if @popup || @drawn_modal

      @window_order.any? { |state| point_in_rect?(x, y, [state[:x], state[:y], state[:width], visible_height(state)]) } ||
        @loose_widgets.any? { |rectangle| point_in_rect?(x, y, rectangle) }
    end

    def hit?(x, y, width, height)
      @loose_widgets << [x, y, width, height] unless @window
      !@disabled && !@blocked && !over_popup? && @window_interaction_allowed && @input.x >= x && @input.x < x + width && @input.y >= y && @input.y < y + height && point_in_rect?(@input.x, @input.y, @interaction_clip)
    end

    def reorder_windows
      @window_order.select! { |state| @window_ranges.any? { |owner, _| owner.equal?(state) } }
      @window_order.push(@window_order.delete(@drawn_modal)) if @drawn_modal
      @window_order.each do |state|
        @window_ranges.each { |owner, commands| @draw_list.commands.concat(commands) if owner.equal?(state) }
      end
      @window_ranges.clear
    end

    def visible_height(state)
      state[:collapsed] ? @row : state[:height]
    end

    def point_in_rect?(x, y, rectangle)
      return true unless rectangle

      x >= rectangle[0] && x < rectangle[0] + rectangle[2] && y >= rectangle[1] && y < rectangle[1] + rectangle[3]
    end

    def clipped(rectangle, clip)
      return rectangle unless clip

      x, y, width, height = rectangle
      x0 = [x.ceil, clip[0]].max
      y0 = [y.ceil, clip[1]].max
      x1 = [(x + width).floor, clip[0] + clip[2]].min
      y1 = [(y + height).floor, clip[1] + clip[3]].min
      x0 < x1 && y0 < y1 ? [x0, y0, x1 - x0, y1 - y0] : nil
    end

    def intersect_clip(left, right)
      return right unless left

      clipped(right, left) || [0, 0, 0, 0]
    end

    def mark_hover(id)
      if @hover_id != id
        @hover_id = id
        @hover_since = @time
      end
      @widget_hovered = true
      @hot = id
    end

    # Every widget claims its ID before it checks for the mouse.
    def claim_id(id)
      @widget_hovered = false
      @last_id = id
      release(id) if @disabled
      return unless @debug
      raise Error, "duplicate widget id: #{id}" if @used_ids.key?(id)

      @used_ids[id] = true
    end

    # Ends what the mouse and the keyboard were doing with a widget.
    def release(id)
      @active = nil if @active == id
      @focus = nil if @focus == id
      @popup = @popup_rect = nil if @popup&.fetch(:id) == id
    end

    def require_options(name, options)
      raise ArgumentError, "#{name} takes the value first and then its options, such as %w[small large], got #{options.inspect}" unless options.respond_to?(:map)
    end

    def require_range(name, range)
      raise ArgumentError, "#{name} takes the value first and then its range, such as 0..10, got #{range.inspect}" unless range.is_a?(Range)
    end

    def set_theme(values)
      raise TypeError, "theme must be a Hash" unless values.respond_to?(:each_pair)

      values.each_pair do |key, value|
        key = key.to_sym
        raise ArgumentError, "unknown theme color: #{key}; use #{DEFAULT_THEME.keys.join(", ")}" unless DEFAULT_THEME.key?(key)

        @theme[key] = Tessel::Color.pack(value).bytes.freeze
      end
      @pale_theme = @theme.transform_values { |color| pale(color) }
    end

    def pale(color) = [*color.first(3).zip(@theme[:window]).map { |pair| pair.sum / 2 }, color[3]]

    def color(key)
      (@disabled ? @pale_theme : @theme).fetch(key)
    end
  end
end
