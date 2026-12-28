# frozen_string_literal: true

require "delegate"

RSpec.describe Twiddle do
  it "has a version number" do
    expect(Twiddle::VERSION).not_to be nil
  end

  it "has a light theme with readable text" do
    brightness = ->(color) { color.first(3).zip([0.2126, 0.7152, 0.0722]).sum { |channel, share| (channel / 255.0)**2.2 * share } }
    ui = Twiddle::Context.new(theme: Twiddle::LIGHT_THEME)
    text = brightness.(ui.theme[:text])

    expect(Twiddle::LIGHT_THEME.keys).to match_array(Twiddle::DEFAULT_THEME.keys)
    contrasts = %i[window title button button_hover slider accent input progress tooltip].map { |key| (brightness.(ui.theme[key]) + 0.05) / (text + 0.05) }
    expect(contrasts).to all(be > 4.5)
    expect(ui.theme(Twiddle::DEFAULT_THEME).theme).to eq(Twiddle::Context.new.theme)
  end

  it "explains a value in the place of the options or the range" do
    ui = Twiddle::Context.new
    ui.frame do |g|
      g.window("w") do
        %i[tabs combo list_box].each { |name| expect { g.public_send(name, "size", %w[a b], "a") }.to raise_error(ArgumentError, /\A#{name} takes the value first and then its options, .* got "a"\z/) }
        %i[slider range_slider].each { |name| expect { g.public_send(name, "size", 0..5, 3) }.to raise_error(ArgumentError, /\A#{name} takes the value first and then its range, .* got 3\z/) }
      end
    end
  end

  it "applies and updates theme colors" do
    ui = Twiddle::Context.new(theme: { window: "#010203" })
    ui.frame { |g| g.window("theme") { g.label("ready") } }
    expect(ui.draw_list.commands.first.last).to eq([1, 2, 3, 255])

    ui.theme(text: [1, 2, 3, 128])
    expect(ui.theme[:text]).to eq([1, 2, 3, 128])
    expect { ui.theme(unknown: [0, 0, 0]) }.to raise_error(ArgumentError, /unknown theme/)
  end

  it "returns a button click once" do
    ui = Twiddle::Context.new
    clicked = []
    ui.frame(events: [{ type: :mouse_move, x: 20, y: 40 }, { type: :mouse_press, x: 20, y: 40 }]) { |g| g.window("x") { clicked << g.button("go") } }
    ui.frame(events: [{ type: :mouse_release, x: 20, y: 40 }]) { |g| g.window("x") { clicked << g.button("go") } }

    expect(clicked).to eq([false, true])
  end

  it "does not click with the middle button or with X11 wheel steps" do
    clicked = [nil, 0, 1, 2, 3, 4, 5].select do |button|
      ui = Twiddle::Context.new
      ui.frame(events: [{ type: :mouse_press, x: 20, y: 10, button: button }]) { |g| g.button("go") }
      result = nil
      ui.frame(events: [{ type: :mouse_release, x: 20, y: 10, button: button }]) { |g| result = g.button("go") }
      result
    end

    expect(clicked).to eq([nil, 0, 1])
  end

  it "calls the button block once per click" do
    ui = Twiddle::Context.new
    count = 0
    [:mouse_press, :mouse_release, :mouse_move].each do |type|
      ui.frame(events: [{ type: type, x: 20, y: 10 }]) { |g| g.button("reset") { count += 1 } }
    end
    expect(count).to eq(1)
  end

  it "shows the edited color and reports changes" do
    ui = Twiddle::Context.new
    changes = []
    color = [255, 0, 0]
    draw = lambda do |*events|
      ui.frame(events: events) { |g| color = g.color_edit("tint", color) { |value| changes << value } }
      ui.render(Tessel::Image.new(200, 80))
    end

    expect(draw.call[175, 30]).to eq([255, 0, 0, 255])
    expect(draw.call({ type: :mouse_press, x: 159, y: 26 })[175, 30]).to eq([*color, 255])
    expect(color[1]).to be > 250
    expect(changes).to eq([color])
  end

  it "leaves room between a plot and the next widget" do
    ui = Twiddle::Context.new
    ui.frame { |g| g.plot_lines("##load", [0, 0], height: 40); g.label("next") }
    line, text = ui.draw_list.commands
    expect(text[3]).to be > line[4]
  end

  it "uses deterministic IDs and keeps invisible suffixes" do
    stack = Twiddle::IdStack.new

    expect(stack.id("speed##one")).not_to eq(stack.id("speed##two"))
    expect(stack.id("speed")).not_to eq(stack.id("color"))
  end

  it "does not click after releasing outside a button" do
    ui = Twiddle::Context.new
    ui.frame(events: [{ type: :mouse_press, x: 5, y: 5 }]) { |g| expect(g.button("go")).to be(false) }
    ui.frame(events: [{ type: :mouse_release, x: 200, y: 200 }]) { |g| expect(g.button("go")).to be(false) }
  end

  it "keeps widget IDs separate across windows" do
    ui = Twiddle::Context.new
    clicks = []
    ui.frame(events: [{ type: :mouse_press, x: 20, y: 40 }]) do |g|
      g.window("first") { clicks << g.button("go") }
      g.window("second", x: 200) { clicks << g.button("go") }
    end
    ui.frame(events: [{ type: :mouse_release, x: 20, y: 40 }]) do |g|
      g.window("first") { clicks << g.button("go") }
      g.window("second", x: 200) { clicks << g.button("go") }
    end
    expect(clicks).to eq([false, false, true, false])
  end

  it "keeps integer slider values and invokes callbacks only on changes" do
    ui = Twiddle::Context.new
    changes = []
    ui.frame { |g| expect(g.slider("count", 5, 0..10) { |v| changes << v }).to eq(5) }
    expect(changes).to be_empty
    ui.frame(events: [{ type: :mouse_press, x: 100, y: 9 }]) do |g|
      expect(g.slider("count", 5, 0..10) { |v| changes << v }).to be_a(Integer)
    end
    expect(changes).to eq([6])
  end

  it "fills a slider from the start of its range" do
    ui = Twiddle::Context.new
    ui.frame { |g| g.slider("count", 15, 10..30, width: 100) }
    expect(ui.draw_list.commands.select { |command| command.first == :fill_rect }.map { |command| command[3] }).to eq([100, 25])
  end

  it "reads Cocoa scroll deltas and scales integer plots proportionally" do
    ui = Twiddle::Context.new
    ui.frame(events: [{ type: :scroll, dx: 2.5, dy: -3.0, modifiers: [:shift] }]) do |g|
      g.plot_lines("values", [0, 1, 2], width: 20, height: 20)
    end
    expect([ui.input.scroll_x, ui.input.scroll_y, ui.input.modifiers]).to eq([2.5, -3.0, [:shift]])
    lines = ui.draw_list.commands.select { |command| command.first == :line }
    expect(lines.first[4]).to eq(10.0)

    ui.frame do |g|
      g.plot_lines("bounded", [0, 10, 20], width: 20, height: 20, minimum: 0, maximum: 10)
    end
    expect(ui.draw_list.commands.select { |command| command.first == :line }.last[4]).to eq(0.0)
    expect { ui.frame { |g| g.plot_lines("bad", [1, 0], minimum: 2, maximum: 1) } }.to raise_error(ArgumentError)
  end

  it "shows the value of a plot under the mouse" do
    ui = Twiddle::Context.new(theme: { tooltip: [1, 2, 3], text: [250, 0, 0] })
    texts = lambda do |plot, x, y, values, **options|
      ui.frame(events: [{ type: :mouse_move, x: x, y: y }]) do |g|
        g.window("load", x: 0, y: 0, width: 200, height: 120) { g.public_send(plot, "##load", values, width: 100, height: 40, **options) }
      end
      ui.draw_list.commands.select { |command| command.first == :text }.map { |command| command[1] } - ["load"]
    end
    left, top = 8, 30

    expect(texts.call(:plot_bars, left + 30, top + 10, [16, 18, 15, 22])).to eq(["18"])
    marked = ui.draw_list.commands.select { |command| command.first == :fill_rect && command[5].first(3) == [250, 0, 0] }
    expect(marked.map { |command| command[1] }).to include(left + 25)
    expect(texts.call(:plot_bars, left + 30, top + 10, [16, Float::NAN, 15, 22])).to eq([])
    expect(texts.call(:plot_lines, left + 52, top + 10, [0.5, 1 / 3r, 2])).to eq(["0.333"])
    expect(texts.call(:plot_lines, left + 95, top + 10, [0.5, 1 / 3r, 2])).to eq(["2"])
    texts.call(:plot_lines, left + 52, top + 10, [10, 15, 30])
    dot = ui.draw_list.commands.find { |command| command.first == :fill_rect && command[5].first(3) == [250, 0, 0] && command[3, 2] == [5, 5] }
    expect(dot[1, 2]).to eq([left + 50 - 2, top + 30 - 2])
    expect(texts.call(:plot_lines, left + 50, top + 10, [7])).to eq(["7"])
    expect(texts.call(:plot_lines, left + 50, 110, [1, 2])).to eq([])
  end

  it "plots bars from zero" do
    ui = Twiddle::Context.new
    bars = lambda do |values, **options|
      ui.frame { |g| g.plot_bars("##bars", values, width: 40, height: 20, **options) }
      ui.draw_list.commands.select { |command| command.first == :fill_rect }.map { |command| command[1, 4] }
    end

    expect(bars.call([1, 2, 0, 4])).to eq([[0, 15, 9, 5], [10, 10, 9, 10], [30, 0, 9, 20]])
    expect(bars.call([1, -1])).to eq([[0, 0, 19, 10], [20, 10, 19, 10]])
    expect(bars.call([Float::NAN, 50, 5], minimum: 0, maximum: 10)).to eq([[13, 0, 12, 20], [26, 10, 13, 10]])
    expect(bars.call([12, 14], minimum: 10, maximum: 20).map { |bar| bar[3] }).to eq([4, 8])
    expect(bars.call([1] * 200).map { |bar| bar[2] }.uniq).to eq([1])
    expect([bars.call([]), bars.call([0, 0])]).to eq([[], []])
    expect { bars.call([1], minimum: 2, maximum: 1) }.to raise_error(ArgumentError, "plot range must not descend")
  end

  it "rasterizes fractional line endpoints without drifting past the target" do
    ui = Twiddle::Context.new
    ui.draw_list.line(0.2, 0.2, 0.4, 3.1, [255, 0, 0, 255])
    image = Tessel::Image.new(4, 4)
    ui.render(image)
    expect(image[0, 3]).to eq([255, 0, 0, 255])
  end

  it "edits radio, drag, color, and text values headlessly" do
    ui = Twiddle::Context.new
    selected = :a
    value = 2.0
    color = [10, 20, 30]
    text = "ab"
    ui.frame(events: [{ type: :mouse_press, x: 20, y: 40 }]) do |g|
      g.window("x") do
        selected = g.radio("B", selected, :b)
        value = g.drag("amount", value)
        color = g.color_edit("color", color)
        text = g.input_text("name", text)
      end
    end
    ui.frame(events: [{ type: :mouse_release, x: 20, y: 40 }]) do |g|
      g.window("x") do
        selected = g.radio("B", selected, :b)
        value = g.drag("amount", value)
        color = g.color_edit("color", color)
        text = g.input_text("name", text)
      end
    end
    expect(selected).to eq(:b)
    expect(value).to be_a(Float)
    expect(color).to eq([10, 20, 30])
    expect(text).to eq("ab")

    text_ui = Twiddle::Context.new
    text_ui.frame(events: [{ type: :mouse_press, x: 20, y: 40 }]) do |g|
      g.window("text") { text = g.input_text("name", text) }
    end
    text_ui.frame(events: [{ type: :key_press, key: :left }, { type: :key_press, char: "!" }]) do |g|
      g.window("text") { text = g.input_text("name", text) }
    end
    expect(text).to eq("a!b")
  end

  it "moves drags, restores ASCII keys, and validates colors" do
    ui = Twiddle::Context.new
    value = 2.0
    ui.frame(events: [{ type: :mouse_press, x: 18, y: 40 }]) do |g|
      g.window("drag") do
        value = g.drag("amount", value, speed: 0.2, range: 0.0..10.0)
        expect(g.wants_mouse?).to be(true)
      end
    end
    ui.frame(events: [{ type: :mouse_move, x: 68, y: 40 }]) do |g|
      g.window("drag") { value = g.drag("amount", value, speed: 0.2, range: 0.0..10.0) }
    end
    expect(value).to eq(10.0)

    text = ""
    input = Twiddle::Context.new
    input.frame(events: [{ type: :mouse_press, x: 20, y: 40 }]) do |g|
      g.window("text") { text = g.input_text("name", text) }
    end
    input.frame(events: [{ type: :key_press, key: :a, modifiers: [:shift] }]) do |g|
      g.window("text") do
        text = g.input_text("name", text)
        expect(g.wants_keyboard?).to be(true)
      end
    end
    expect(text).to eq("A")

    expect { input.frame { |g| g.color_edit("bad", [0, 0]) } }.to raise_error(ArgumentError)
  end

  it "moves windows and keeps same-line and collapsing layout state" do
    ui = Twiddle::Context.new
    ui.frame(events: [{ type: :mouse_press, x: 20, y: 20 }]) { |g| g.window("x") { g.label("title") } }
    ui.frame(events: [{ type: :mouse_move, x: 60, y: 50 }]) { |g| g.window("x") { g.label("title") } }
    expect(ui.draw_list.commands.first[1, 2]).to eq([50, 40])

    ui.frame do |g|
      g.window("layout") do
        g.button("a")
        g.same_line
        g.button("b")
      end
    end
    buttons = ui.draw_list.commands.select { |command| command.first == :fill_rect && command[3] == 100 && command[4] == 22 }
    expect(buttons.map { |command| command[1, 2] }).to eq([[18, 40], [128, 40]])

    open = true
    ui.frame(events: [{ type: :mouse_press, x: 20, y: 40 }]) do |g|
      g.window("collapse") { open = g.collapsing_header("Advanced", open: open) { g.label("body") } }
    end
    ui.frame(events: [{ type: :mouse_release, x: 20, y: 40 }]) do |g|
      g.window("collapse") { open = g.collapsing_header("Advanced", open: open) { g.label("body") } }
    end
    expect(open).to be(false)
  end

  it "opens the nodes of a tree, whose rows can share labels" do
    ui = Twiddle::Context.new(debug: true)
    seen = nil
    frame = lambda do |*events|
      seen = []
      ui.frame(events: events) do |g|
        g.window("scene", x: 0, y: 0, width: 200, height: 200) do
          %w[left right].each do |side|
            clicked = g.tree_node(side, open: side == "left") { seen << :"#{side}_hand" if g.tree_node("hand", selected: side == "left") }
            seen << side if clicked
          end
        end
      end
      ui.draw_list.commands.filter_map { |command| [command[1], command[2], command[3]] if command.first == :text }.drop(1)
    end
    click = ->(x, y) { frame.call({ type: :mouse_press, x: x, y: y }) && frame.call({ type: :mouse_release, x: x, y: y }) }

    rows = frame.call
    expect(rows.map(&:first)).to eq(%w[left hand right])
    expect(rows[1][1] - rows[0][1]).to eq(16)
    expect(rows[2][1]).to eq(rows[0][1])

    click.call(*rows[1].drop(1))
    expect(seen).to eq([:left_hand])
    expect(click.call(*rows[2].drop(1)).map(&:first)).to eq(%w[left hand right hand])
    expect(seen).to eq(["right"])
    expect(click.call(*rows[0].drop(1)).map(&:first)).to eq(%w[left right hand])
  end

  it "resizes a window by its corner without clicking the widget below it" do
    ui = Twiddle::Context.new
    clicked = false
    frame = lambda do |*events|
      ui.frame(events: events) { |g| g.window("tools", x: 0, y: 0, width: 100, height: 70) { clicked ||= g.button("go", width: 92, height: 60) } }
      ui.draw_list.commands.first[1, 4]
    end
    expect(frame.call).to eq([0, 0, 100, 70])
    frame.call({ type: :mouse_press, x: 97, y: 66 })
    frame.call({ type: :mouse_move, x: 157, y: 96 })
    expect(frame.call({ type: :mouse_release, x: 157, y: 96 })).to eq([0, 0, 160, 100])

    frame.call({ type: :mouse_press, x: 157, y: 96 })
    expect(frame.call({ type: :mouse_move, x: -300, y: -300 })).to eq([0, 0, 80, 66])
    frame.call({ type: :mouse_release, x: -300, y: -300 })
    expect(frame.call({ type: :mouse_move, x: 50, y: 50 })).to eq([0, 0, 80, 66])
    expect(clicked).to be(false)
  end

  describe "layout" do
    let(:draw) do
      lambda do |ui, *events, titles: %w[a b]|
        ui.frame(events: events) { |g| titles.each { |title| g.window(title, x: 0, y: 0, width: 100, height: 80) { g.label(title) } } }
        ui.render(Tessel::Image.new(320, 200)).bytes
      end
    end

    it "restores the places, the sizes, and the order of the windows in the next run" do
      ui = Twiddle::Context.new
      draw.call(ui)
      draw.call(ui, { type: :mouse_press, x: 20, y: 10 })
      draw.call(ui, { type: :mouse_release, x: 130, y: 100 })
      draw.call(ui, { type: :mouse_press, x: 97, y: 76 })
      draw.call(ui, { type: :mouse_release, x: 127, y: 96 })
      draw.call(ui, { type: :mouse_press, x: 121, y: 10 })
      screen = draw.call(ui, { type: :mouse_release, x: 121, y: 10 })
      expect(ui.layout.to_a).to eq([["b", { "x" => 110, "y" => 90, "width" => 100, "height" => 80, "collapsed" => false }],
                                    ["a", { "x" => 0, "y" => 0, "width" => 130, "height" => 100, "collapsed" => true }]])

      restored = Twiddle::Context.new
      restored.layout = JSON.parse(JSON.generate(ui.layout))
      expect(draw.call(restored)).to eq(screen)
      expect(restored.layout.to_a).to eq(ui.layout.to_a)
    end

    it "keeps the place of a window that is not drawn yet" do
      ui = Twiddle::Context.new
      place = { "x" => 30, "y" => 20, "width" => 90, "height" => 70, "collapsed" => false }
      ui.layout = { "b" => place }
      draw.call(ui, titles: %w[a])
      expect(ui.layout["b"]).to eq(place)
      draw.call(ui)
      expect(ui.layout["b"]).to eq(place)
    end

    it "moves a window back whose title is outside of the image" do
      ui = Twiddle::Context.new
      far = { "width" => 100, "height" => 80 }
      ui.layout = { "a" => { "x" => 1900, "y" => 1000, **far }, "b" => { "x" => -500, "y" => -9, **far } }
      2.times { draw.call(ui) }
      expect(ui.layout.transform_values { |place| place.values_at("x", "y") }).to eq("a" => [280, 178], "b" => [-60, 0])
    end

    it "rejects a layout without usable numbers" do
      ui = Twiddle::Context.new
      expect { ui.layout = { "a" => { "x" => 1, "y" => "2", "width" => 90, "height" => 70 } } }.to raise_error(ArgumentError, /window "a" needs finite numbers/)
      expect(ui.layout).to eq({})
    end
  end

  it "cuts long titles and options before the marks to their right" do
    draw = lambda do |title, option|
      ui = Twiddle::Context.new
      image = Tessel::Image.new(320, 100)
      ui.frame(events: []) { |g| g.window(title, x: 0, y: 0, width: 200, height: 90) { g.combo("##mode", option, [option], width: 160) } }
      ui.render(image)
    end
    long = draw.call("W" * 60, "W" * 60)
    short = draw.call("W", "W")
    [[178, 0, 142, 30], [150, 30, 170, 24]].each { |area| expect(long.crop(*area).bytes == short.crop(*area).bytes).to be(true), area.inspect }
    expect(long.crop(0, 0, 178, 22)).not_to eq(short.crop(0, 0, 178, 22))
  end

  it "narrows widgets to a small window" do
    ui = Twiddle::Context.new
    value = 0
    frame = ->(*events) { ui.frame(events: events) { |g| g.window("small", x: 0, y: 0, width: 100, height: 90) { value = g.slider("size", value, 0..10) } } }
    frame.call
    frame.call({ type: :mouse_press, x: 91, y: 42 })
    expect(value).to eq(10)
  end

  it "marks the scroll position only when a window has more content than room" do
    ui = Twiddle::Context.new
    bar = lambda do |rows, *events|
      ui.frame(events: events) { |g| g.window("list", x: 0, y: 0, width: 100, height: 122) { rows.times { |row| g.label("row #{row}") } } }
      ui.draw_list.commands.find { |command| command[0] == :fill_rect && command[1] == 96 && command[3] == 3 }&.values_at(2, 4)
    end
    expect(bar.call(3)).to be_nil
    top, height = bar.call(20)
    expect([top, height]).to eq([22, 18])
    expect(bar.call(20, { type: :mouse_move, x: 50, y: 60 }, { type: :scroll, dy: -100 }).first).to eq(22 + 90 - height)
  end

  describe "text input" do
    let(:ui) { Twiddle::Context.new }
    let(:texts) { { "a" => "ab", "b" => "" } }

    def type(*events, width: 180, &on_change)
      ui.frame(events: events.map { |event| { type: :key_press, **event } }) { |g| fields(g, width, &on_change) }
      texts["a"]
    end

    def click(x, y)
      ui.frame(events: [{ type: :mouse_press, x: x, y: y }]) { |g| fields(g, 180) }
      ui.frame(events: [{ type: :mouse_release, x: x, y: y }]) { |g| fields(g, 180) }
    end

    def fields(context, width, &on_change)
      texts.each_key { |label| texts[label] = context.input_text(label, texts[label], width: width, &on_change) }
    end

    it "applies characters and editing keys in the order they were typed" do
      click(5, 5)
      expect(type({ key: :c, char: "c" }, { key: :backspace, char: "\x7F" }, { key: :left }, { char: "x" })).to eq("axb")
    end

    it "ignores control characters, function keys, and shortcuts" do
      click(5, 5)
      expect(type({ key: :left, char: "\uF702" }, { key: :f1, char: "\uF704" }, { key: :v, char: "v", modifiers: [:command] })).to eq("ab")
      expect(type({ key: :c, char: "c" })).to eq("acb")
    end

    it "types on Wayland with an rbgl version that reports modifier masks" do
      click(5, 5)
      expect(type({ key: :c, modifiers: { depressed: 0, latched: 0, locked: 0, group: 0 } })).to eq("abc")
    end

    it "types digits from backends that only name their keys" do
      click(5, 5)
      expect(type({ key: :one }, { key: :zero })).to eq("ab10")
    end

    it "reports every change without modifying the string it returned" do
      changes = []
      click(5, 5)
      first = type({ char: "c" }) { |value| changes << value }
      type({ char: "d" }) { |value| changes << value }

      expect(changes).to eq(%w[abc abcd])
      expect(first).to eq("abc")
    end

    def shortcut(name, **event) = { key: name, char: name.to_s, modifiers: [:command], **event }

    it "copies, cuts, and pastes at the cursor in the order of the keys" do
      click(5, 5)
      expect(type(shortcut(:c), { key: :left }, shortcut(:v), { char: "!" })).to eq("aab!b")
      expect(type(shortcut(:x), { char: "x" }, shortcut(:v))).to eq("xaab!b")
      type({ key: :tab })
      type(shortcut(:v))
      expect(texts["b"]).to eq("aab!b")
    end

    it "replaces the text after select all" do
      click(5, 5)
      type(shortcut(:a))
      selection = ui.draw_list.commands.count { |command| command.first == :fill_rect && command[5] == ui.theme[:button_hover] }
      expect(selection).to eq(1)
      expect(type({ key: :left_meta, char: "" }, { char: "x" }, { char: "y" })).to eq("xy")
      expect(type(shortcut(:a), { key: :backspace, char: "\x7F" })).to eq("")
      expect(type({ char: "abc" }, shortcut(:a), { key: :left }, { char: "1" }, shortcut(:a), { key: :right }, { char: "2" })).to eq("1abc2")
      expect(type(shortcut(:c), shortcut(:a), shortcut(:v), shortcut(:v))).to eq("1abc21abc2")
    end

    it "drops the selection after a click and in a field without focus" do
      click(5, 5)
      type(shortcut(:a))
      click(175, 5)
      expect(type({ char: "c" })).to eq("abc")
      type(shortcut(:a), { key: :tab })
      type({ key: :tab })
      expect(type({ char: "d" })).to eq("abcd")
    end

    it "finds shortcuts by the letter of the layout and by the key without one" do
      click(5, 5)
      expect(type({ key: :i, char: "c", modifiers: [:command] }, { key: :period, char: "v", modifiers: [:command] })).to eq("abab")
      expect(type({ key: :x, char: "\x18", modifiers: [:control] })).to eq("")
      expect(type({ key: :v, modifiers: ["control"] })).to eq("abab")
      expect(type({ key: :v, char: "√", modifiers: [:option] })).to eq("abab√")
    end

    it "shows a hint while a field is empty" do
      drawn = lambda do |value, method = :input_text, **options|
        ui.frame { |g| g.public_send(method, "##a", value, hint: "a hint in two lines", **options) }
        ui.draw_list.commands.filter_map { |command| command[1] if command.first == :text && !command[1].empty? }
      end

      expect(drawn.call("")).to eq(["a hint in two lines"])
      expect(drawn.call("x")).to eq(["x"])
      expect(drawn.call("", :text_area, width: 90).length).to be > 1
    end

    it "hides a password from the screen and the clipboard" do
      clipboard = Struct.new(:clipboard_text).new("old")
      field = Twiddle::Context.new(clipboard: clipboard)
      text = "secret"
      draw = ->(*events) { field.frame(events: events) { |g| text = g.input_text("##a", text, password: true) } }
      draw.call({ type: :mouse_press, x: 5, y: 5 }, { type: :mouse_release, x: 5, y: 5 })
      draw.call(*[{ char: "!" }, shortcut(:c), shortcut(:a), shortcut(:x)].map { |event| { type: :key_press, **event } })

      expect([text, clipboard.clipboard_text]).to eq(["secret!", "old"])
      expect(field.draw_list.commands.filter_map { |command| command[1] if command.first == :text }).to eq(["*******"])

      # The mouse finds the characters by the places of the stars.
      star = Glyphic.default.measure("*").first
      draw.call({ type: :mouse_press, x: 4 + 2 * star, y: 5 }, { type: :mouse_release, x: 4 + 2 * star, y: 5 })
      draw.call({ type: :key_press, char: "-" })
      expect(text).to eq("se-cret!")
    end

    it "uses the clipboard that the program supplies" do
      clipboard = Struct.new(:clipboard_text).new("1\n2\t\xFF3")
      field = Twiddle::Context.new(clipboard: clipboard)
      text = ""
      draw = ->(events) { field.frame(events: events) { |g| text = g.input_text("a", text) } }
      draw.call([{ type: :mouse_press, x: 5, y: 5 }, { type: :mouse_release, x: 5, y: 5 }, { type: :key_press, **shortcut(:v) }])
      expect(text).to eq("123")
      draw.call([{ type: :key_press, **shortcut(:c) }])
      expect(clipboard.clipboard_text).to eq("123")
      draw.call([{ type: :key_press, **shortcut(:x) }, { type: :key_press, **shortcut(:c) }])
      expect([text, clipboard.clipboard_text]).to eq(["", "123"])
      clipboard.clipboard_text = nil
      draw.call([{ type: :key_press, **shortcut(:v) }])
      expect(text).to eq("")
    end

    it "selects a part of the text with Shift and replaces, copies, or deletes it" do
      extend = ->(key) { { key: key, modifiers: [:shift] } }
      texts["a"] = "one two"
      click(5, 5)
      type(extend.(:left), extend.(:left), extend.(:left))
      selection = ui.draw_list.commands.find { |command| command.first == :fill_rect && command[5] == ui.theme[:button_hover] }
      expect([selection[1], selection[3]]).to eq([4 + Glyphic.default.text_width("one "), Glyphic.default.text_width("two")])

      expect(type(shortcut(:c), { char: "2" }, shortcut(:v))).to eq("one 2two")
      expect(type(extend.(:home), extend.(:right), { key: :delete })).to eq("o")
      expect(type({ char: "abc" }, extend.(:left), extend.(:left), { key: :left }, { char: "1" })).to eq("oa1bc")
      expect(type(extend.(:end), { key: :right }, { char: "2" }, extend.(:left), shortcut(:x), shortcut(:v), shortcut(:v))).to eq("oa1bc22")
    end

    it "selects the text that the mouse is dragged over" do
      texts["a"] = "MMMMMM"
      width = Glyphic.default.text_width("M")
      drag = lambda do |*events|
        events.each { |type, column| ui.frame(events: [{ type: type, x: 4 + column * width, y: 5 }]) { |g| fields(g, 180) } }
      end
      drag.([:mouse_press, 1], [:mouse_release, 1])
      expect(type({ char: "x" }, { key: :backspace })).to eq("MMMMMM")
      expect(type({ char: "!" })).to eq("MMMMMM!")

      drag.([:mouse_press, 1], [:mouse_move, 90], [:mouse_move, 3], [:mouse_release, 3], [:mouse_move, 5])
      expect(type({ char: "-" })).to eq("M-MMM!")
      drag.([:mouse_press, 4], [:mouse_move, -50], [:mouse_release, -50])
      expect(type(shortcut(:x))).to eq("M!")
      selected = -> { ui.draw_list.commands.any? { |command| command[0] == :fill_rect && command[5] == ui.theme[:button_hover] } }
      drag.([:mouse_press, 1], [:mouse_move, 0], [:mouse_release, 0])
      expect(selected.call).to be(true)
      type({ key: :enter })
      expect(selected.call).to be(false)
      drag.([:mouse_press, 1], [:mouse_release, 1])
      ui.frame(delta_time: 1) { |g| fields(g, 180) }
      drag.([:mouse_press, 1], [:mouse_move, 2], [:mouse_move, 1], [:mouse_release, 1])
      expect(type({ char: "y" })).to eq("My!")
    end

    it "survives a drag that continues after the text became shorter" do
      ui.frame(events: [{ type: :mouse_press, x: 5, y: 5 }]) { |g| fields(g, 180) }
      ui.frame(events: [{ type: :mouse_press, x: 100, y: 5 }]) { |g| fields(g, 180) }
      type({ key: :backspace }, { key: :backspace })
      ui.frame(events: [{ type: :mouse_move, x: 5, y: 5 }]) { |g| fields(g, 180) }
      expect(type({ char: "c" })).to eq("c")
    end

    it "keeps the selection when the clipboard has no text" do
      click(5, 5)
      expect(type(shortcut(:a), shortcut(:v), shortcut(:c), { key: :right }, shortcut(:v))).to eq("abab")
    end

    it "takes back typing by words, and pastes, cuts, and deletions one by one" do
      click(5, 5)
      type({ key: :a, modifiers: [:command] }, { char: "o" }, { char: "n" })
      type({ char: "e" }, { char: " " }, { char: "t" }, { char: "w" }, { char: "o" })
      type({ key: :backspace }, { key: :backspace }, shortcut(:x), shortcut(:v), shortcut(:v))
      steps = [texts["a"], *Array.new(7) { type(shortcut(:z)) }]
      expect(steps).to eq(["one tone t", "one t", "", "one t", "one two", "one ", "ab", "ab"])

      expect(type({ char: "x" })).to eq("x")
      type(shortcut(:z))
      expect(type({ key: :right }, { char: "c" }, shortcut(:z), { key: :z, modifiers: %i[control shift] })).to eq("abc")
      type(shortcut(:z), shortcut(:z), shortcut(:y))
      expect(texts["a"]).to eq("abc")
      type({ key: :left }, { char: "1" }, { key: :left }, { char: "2" })
      expect([type(shortcut(:z)), type(shortcut(:z))]).to eq(%w[ab1c abc])
    end

    it "keeps the steps of a field until the program changes its text" do
      click(5, 5)
      type({ char: "c" }, { key: :tab })
      type({ key: :tab })
      expect(type(shortcut(:z))).to eq("ab")
      type(shortcut(:y), { key: :enter })
      texts["a"] = "new"
      type
      click(5, 5)
      expect(type(shortcut(:z), shortcut(:y))).to eq("new")
    end

    it "places the cursor where a focused field is clicked" do
      click(5, 5)
      ui.frame(delta_time: 1) { |g| fields(g, 180) }
      click(5, 5)
      expect(type({ char: "x" })).to eq("xab")
    end

    it "moves and deletes by words, and by lines with Command" do
      { "two  words_1, 三つの単語" => [[:alt, :left, 17], [:option, :left, 15], [:control, :left, 14], [:alt, :left, 5], [:alt, :right, 12], [:alt, :right, 15]],
        "a b" => [[:command, :left, 0], [:meta, :right, 3], [:control, :left, 2], [:super, :left, 0]] }.each do |value, steps|
        type({ key: :escape })
        texts["a"] = value
        ui.frame(delta_time: 1) { |g| fields(g, 180) }
        click(150, 5)
        steps.each do |modifier, key, position|
          type({ key: key, modifiers: [modifier] })
          expect(type({ char: "|" }).index("|")).to eq(position), "#{modifier} #{key} in #{value}"
          type({ key: :backspace })
        end
      end

      type({ key: :escape })
      texts["a"] = "one two three"
      click(5, 5)
      expect(type({ key: :backspace, char: "\x7F", modifiers: [:alt] })).to eq("one two ")
      expect(type({ key: :left, modifiers: [:control, :shift] }, { char: "2" })).to eq("one 2")
      expect(type({ key: :z, char: "z", modifiers: [:command] }, { key: :z, char: "z", modifiers: [:command] })).to eq("one two three")
      expect(type({ key: :left, modifiers: [:command] }, { key: :delete, modifiers: [:control] })).to eq(" two three")
      expect(type({ key: :right, modifiers: [:command] }, { key: :backspace, modifiers: [:command] })).to eq("")
    end

    it "puts the cursor where text from right to left is drawn" do
      skip "needs Glyphic 0.8" unless Glyphic.const_defined?(:RightToLeft)

      texts["a"] = "\u05D0\u05D1 \u05D2"
      click(5, 5)
      ui.frame(delta_time: 1) { |g| fields(g, 180) }
      click(5 + Glyphic.default.text_width(texts["a"]), 5)
      expect(type({ char: "x" }).index("x")).to eq(0)
      type({ key: :backspace })
      expect(type({ key: :left }, { char: "x" }).index("x")).to eq(1)
      type({ key: :backspace })
      expect(type({ key: :left, modifiers: [:alt] }, { char: "x" }).index("x")).to eq(2)
      # Other letters turn the line, and the keys with it.
      expect(type({ key: :left }, { key: :backspace })).to eq("\u05D0x \u05D2")
    end

    it "selects a word with two clicks and everything with three" do
      texts["a"] = "one two"
      width = ->(text) { 5 + Glyphic.default.text_width(text) }
      click(5, 5)
      2.times { click(width.("one t"), 5) }
      expect(type({ char: "2" })).to eq("one 2")
      ui.frame(delta_time: 1) { |g| fields(g, 180) }
      3.times { click(5, 5) }
      expect(type({ char: "x" })).to eq("x")

      # A drag that starts with two clicks selects whole words.
      type({ key: :escape })
      texts["a"] = "one two three"
      ui.frame(delta_time: 1) { |g| fields(g, 180) }
      click(width.("one t"), 5)
      ui.frame(events: [{ type: :mouse_press, x: width.("one t"), y: 5 }]) { |g| fields(g, 180) }
      ui.frame(events: [{ type: :mouse_move, x: width.("o"), y: 5 }]) { |g| fields(g, 180) }
      ui.frame(events: [{ type: :mouse_release, x: width.("o"), y: 5 }]) { |g| fields(g, 180) }
      expect(type({ char: "x" })).to eq("x three")

      # Slow clicks, and clicks on two places, are single ones.
      type({ key: :escape })
      texts["a"] = "one two"
      2.times do
        ui.frame(delta_time: 1) { |g| fields(g, 180) }
        click(5, 5)
      end
      click(width.("one t"), 5)
      expect(type({ char: "x" })).to eq("one txwo")
    end

    it "does not show where the words of a password end" do
      draw = ->(*events) { ui.frame(events: events) { |g| texts["a"] = g.input_text("a", texts["a"], password: true) } }
      texts["a"] = "my secret"
      draw.({ type: :mouse_press, x: 5, y: 5 }, { type: :mouse_release, x: 5, y: 5 })
      draw.({ type: :key_press, key: :backspace, modifiers: [:alt] })
      expect(texts["a"]).to eq("")
    end

    it "types into the next field what follows a Tab in the same frame" do
      click(5, 5)
      type({ char: "x" }, { key: :tab, char: "\t" }, { char: "y" }, { char: "z" }, { key: :tab, char: "\t" }, { char: "w" })
      type
      type
      expect(texts).to eq("a" => "abxw", "b" => "yz")
      type({ key: :enter }, { char: "q" })
      click(5, 5)
      expect(type).to eq("abxw")
    end

    it "moves between fields with Tab and leaves them with Enter" do
      click(5, 5)
      type({ key: :tab, char: "\t" })
      type({ char: "x" })
      type({ key: :tab, char: "\t", modifiers: [:shift] })
      type({ char: "y" })
      expect(texts).to eq("a" => "aby", "b" => "x")

      type({ key: :enter, char: "\r" })
      type({ char: "z" })
      expect(texts).to eq("a" => "aby", "b" => "x")
      expect(ui.wants_keyboard?).to be(false)
    end

    it "keeps long text and the cursor inside the field" do
      click(5, 5)
      type({ char: "M" * 20 }, width: 60)
      image = Tessel::Image.new(200, 26, fill: [0, 0, 0, 255])
      ui.render(image)
      background = image.bytes.unpack("N*").each_slice(200).flat_map { |row| row[60, 8] }.uniq
      cursor = ui.draw_list.commands.find { |command| command.first == :line }

      expect(background).to eq([0x000000ff])
      expect(cursor[1]).to be_between(4, 59)
    end
  end

  describe "text area" do
    let(:clipboard) { Struct.new(:clipboard_text).new("") }
    let(:ui) { Twiddle::Context.new(clipboard: clipboard) }
    let(:letter) { Glyphic.default.text_width("M") }
    let(:line_height) { Glyphic.default.line_height + 4 }

    # Ten letters fit in a line.
    def edit(text, *events, rows: 3, &on_change)
      ui.frame(events: events) { |g| text = g.text_area("notes", text, rows: rows, width: 12 + 10 * letter, &on_change) }
      text
    end

    def key(name, *modifiers, char: nil) = { type: :key_press, key: name, char: char, modifiers: modifiers }
    def write(text) = key(nil, char: text)
    def mouse(type, line, column) = { type: type, x: 4 + column * letter, y: 5 + line * line_height }

    def click(text, line, column)
      edit(edit(text, mouse(:mouse_press, line, column)), mouse(:mouse_release, line, column))
    end

    def shown_lines
      ui.draw_list.commands.select { |command| command[0] == :text && command[2] == 4 }.map { |command| command[1] }
    end

    it "places the cursor in the line that is clicked and starts new lines with Enter" do
      changes = []
      text = click("one\ntwo\nthree", 1, 1)
      text = edit(text, key(:enter, char: "\r"), write("x")) { |value| changes << value }
      expect(text).to eq("one\nt\nxwo\nthree")
      expect(changes).to eq([text])
      expect(ui.wants_keyboard?).to be(true)

      expect(edit(text, key(:backspace), key(:backspace), key(:escape), write("y"))).to eq("one\ntwo\nthree")
      edit(text)
      expect(ui.wants_keyboard?).to be(false)
    end

    it "wraps at spaces, and inside words that are wider than the area" do
      edit("one two three four\n\nabcdefghijklmno pq rs", rows: 8)
      expect(shown_lines).to eq(["one two ", "three four", "", "abcdefghij", "klmno pq ", "rs"])
      edit("abcdefghij      k", rows: 8)
      expect(shown_lines).to eq(["abcdefghij      ", "k"])
      edit("", rows: 8)
      expect(shown_lines).to eq([""])
    end

    it "moves between lines and keeps the column" do
      text = click("abcdef\nx\nabcdef", 0, 4)
      expect(edit(text, key(:down), write("1"))).to eq("abcdef\nx1\nabcdef")
      expect(edit(text, key(:backspace), key(:up), key(:right), key(:right), key(:right), key(:down), key(:down), write("2"))).to eq("abcdef\nx\nabcd2ef")
      expect(edit(text, key(:home), write("3"), key(:end), write("4"), key(:up), key(:up), key(:up), write("5"))).to eq("5abcdef\nx\n3abcd2ef4")
      expect(edit(text, key(:down), key(:down), key(:down), write("6"))).to eq("5abcdef\nx\n3abcd2ef46")
    end

    it "moves to the ends of a wrapped line" do
      text = click("one two three", 0, 2)
      expect(edit(text, key(:end), write("!"))).to eq("one two! three")
      expect(edit(text, key(:down), key(:home), write("?"))).to eq("one two! ?three")
    end

    it "copies, replaces, and restores a selection over several lines" do
      text = click("one\ntwo\nthree", 0, 1)
      text = edit(text, key(:x, :command), key(:v, :command))
      expect([text, clipboard.clipboard_text]).to eq(["one\ntwo\nthree", ""])

      text = edit(text, key(:down, :shift), key(:down, :shift), key(:c, :command), write("-"))
      expect([text, clipboard.clipboard_text]).to eq(["o-hree", "ne\ntwo\nt"])
      clipboard.clipboard_text = "1\r\n\t2\r3\e"
      expect(edit(text, key(:v, :control))).to eq("o-1\n\t2\n3hree")
      expect(edit(text, key(:z, :control), key(:z, :control))).to eq("one\ntwo\nthree")
      expect(edit(text, key(:x, :control))).to eq("ohree")
    end

    it "selects with the mouse and marks every selected line" do
      text = edit("one\n\nthree", mouse(:mouse_press, 0, 1))
      text = edit(text, mouse(:mouse_move, 2, 2))
      text = edit(text, mouse(:mouse_release, 2, 2))
      marks = ui.draw_list.commands.select { |command| command[0] == :fill_rect && command[5] == ui.theme[:button_hover] }
      expect(marks.map { |command| [command[1], command[3]] }).to eq([[4 + letter, 2 * letter + 4], [4, 4], [4, 2 * letter]])
      expect(edit(text, key(:delete))).to eq("oree")
    end

    it "selects a line with three clicks, and a word at its end with two" do
      replace = lambda do |clicks, line, column|
        ui.frame(delta_time: 1) {}
        text = "one two\n\nthree"
        clicks.times { text = click(text, line, column) }
        edit(text, write("-"))
      end
      expect([[0, 0], [0, 7], [1, 0], [2, 5]].map { |line, column| replace.call(3, line, column) }).to eq(["-\n\nthree", "-\n\nthree", "one two\n-\nthree", "one two\n\n-"])
      expect([[0, 7], [1, 0], [2, 5]].map { |line, column| replace.call(2, line, column) }).to eq(["one -\n\nthree", "one two\n-\nthree", "one two\n\n-"])
    end

    it "deletes only the selection with the keys that delete a word" do
      text = click("one two", 0, 7)
      expect(edit(text, key(:left, :shift), key(:backspace, :alt))).to eq("one tw")
    end

    it "scrolls to the cursor and with the wheel, but not its window" do
      text = (1..20).map(&:to_s).join("\n")
      draw = lambda do |*events|
        ui.frame(events: events) { |g| g.window("w", x: 0, y: 0, height: 80) { text = g.text_area("##a", text, rows: 3); g.spacing(200) } }
        ui.draw_list.commands.select { |command| command[0] == :text && command[2] == 12 }.map { |command| command[1] }
      end
      at = ->(type, **event) { { type: type, x: 20, y: 40, **event } }
      expect(draw.call.first).to eq("1")
      draw.(at.(:mouse_press))
      draw.(at.(:mouse_release))
      expect(draw.(*Array.new(9) { key(:down) })).to include("10")
      expect(draw.(at.(:scroll, dy: 50))).to include("1", "3")
      expect(draw.()).to include("1", "3")
      expect(draw.(at.(:scroll, dy: -500)).last).to eq("20")
      expect(draw.(key(:up))).to include("9")
      expect(draw.(key(:page_down), key(:page_down))).to include("15")

      text = "short"
      draw.(at.(:mouse_press, x: 200, y: 200), at.(:mouse_release))
      expect(draw.()).to eq(["short"])
    end

    it "shows what the program adds to the text" do
      log = +"one"
      edit(log)
      log << "\ntwo"
      edit(log)
      expect(shown_lines).to eq(%w[one two])
      expect { edit(log, rows: 0) }.to raise_error(ArgumentError, "text area rows must be positive")
    end
  end

  it "shows the label of a text field beside it unless it is only an ID" do
    ui = Twiddle::Context.new
    ui.frame do |g|
      g.input_text("name", "Ada", width: 100)
      g.input_number("##count", 3, range: 0..9, width: 100)
    end
    texts = ui.draw_list.commands.select { |command| command.first == :text }

    expect(texts.map { |command| command[1] }).to eq(%w[Ada name 3])
    expect(texts[1][2]).to be > 100
  end

  it "shows the label of a plot beside it unless it is only an ID" do
    ui = Twiddle::Context.new
    texts = lambda do |label, values|
      ui.frame { |g| g.plot_lines(label, values, width: 100); g.same_line; g.label("next") }
      ui.draw_list.commands.select { |command| command[0] == :text }.map { |command| command[1, 2] }
    end

    [[1, 2], []].each do |values|
      expect(texts.call("fps", values)).to eq([["fps", 108], ["next", 118 + Glyphic.default.measure("fps").first]])
      expect(texts.call("##fps", values)).to eq([["next", 110]])
    end
  end

  it "hides ID suffixes in every widget label" do
    ui = Twiddle::Context.new
    ui.frame do |g|
      g.window("panel##1") do
        g.slider("speed##2", 1.0, 0.0..2.0)
        g.drag("angle##3", 1.0)
        g.checkbox("on##4", true)
        g.color_edit("tint##5", [1, 2, 3])
      end
    end
    texts = ui.draw_list.commands.select { |command| command.first == :text }.map { |command| command[1] }

    expect(texts).to eq(["panel", "speed: 1.0", "angle: 1.0", "on", "tint R: 1", "tint G: 2", "tint B: 3"])
  end

  it "shows a different mark for checked and selected states" do
    render = lambda do |checked, selected|
      ui = Twiddle::Context.new
      ui.frame do |g|
        g.checkbox("a", checked)
        g.radio("b", selected, :b)
      end
      image = Tessel::Image.new(160, 50)
      ui.render(image)
      [image[12, 11], image[12, 33]]
    end

    expect(render.call(true, :b)).to all(eq([100, 180, 240, 255]))
    expect(render.call(false, :a)).not_to include([100, 180, 240, 255])
  end

  it "shows small numbers of sliders and drags with enough decimals" do
    ui = Twiddle::Context.new
    ui.frame do |g|
      g.slider("a", 0.00042, 0..0.001)
      g.slider("b", 0.123456, 0..1)
      g.drag("c", 0.00012, speed: 0.00001)
      g.drag("d", 0.123456, speed: 0)
      g.slider("e", 0.000123456, 0.0001..1, logarithmic: true)
    end
    texts = ui.draw_list.commands.filter_map { |command| command[1] if command[0] == :text }
    expect(texts).to eq(["a: 0.00042", "b: 0.123", "c: 0.00012", "d: 0.123", "e: 0.000123"])
  end

  it "moves a logarithmic slider by the same factor for the same distance" do
    ui = Twiddle::Context.new
    value = 20.0
    values = [8, 58, 108, 158, 300].map.with_index do |x, index|
      ui.frame(events: [{ type: index.zero? ? :mouse_press : :mouse_move, x:, y: 18 }]) do |g|
        g.window("w", x: 0, y: -14, width: 260, height: 100) { value = g.slider("hz", value, 20..20_000, width: 200, logarithmic: true) }
      end
      [value, ui.draw_list.commands.reverse.find { |command| command[0] == :fill_rect && command[4] == 4 }[3]]
    end
    expect(values.map(&:last)).to eq([0, 50, 100, 150, 200])
    expect(values[2][0] / values[1][0]).to be_within(0.01).of(values[3][0] / values[2][0])
    expect(values.values_at(0, -1).map(&:first)).to eq([20, 20_000])

    ui = Twiddle::Context.new
    ui.frame { |g| expect(g.slider("n", 0, 0.4..10, logarithmic: true)).to eq(0) }
    expect { ui.frame { |g| g.slider("n", 1, 0..10, logarithmic: true) } }.to raise_error(ArgumentError, "a logarithmic slider needs a range above 0")
  end

  it "drags both ends of a range slider" do
    ui = Twiddle::Context.new
    value = 20..80
    changes = []
    drag = lambda do |*xs|
      xs.each_with_index do |x, index|
        ui.frame(events: [{ type: index.zero? ? :mouse_press : :mouse_move, x: x, y: 9 }]) { |g| value = g.range_slider("age", value, 0..100, width: 200) { |range| changes << range } }
      end
      ui.frame(events: [{ type: :mouse_release, x: xs.last, y: 9 }]) { |g| value = g.range_slider("age", value, 0..100, width: 200) }
      value
    end
    ui.frame { |g| expect(g.range_slider("age", value, 0..100, width: 200) { |range| changes << range }).to eq(20..80) }
    expect(changes).to be_empty
    expect(ui.draw_list.commands.find { |command| command.first == :text }[1]).to eq("age: 20 - 80")

    expect(drag.call(38, 60)).to eq(30..80)
    expect(changes).to eq([19..80, 30..80])
    expect(drag.call(162, 500)).to eq(30..100)
    # The lower end passes the upper one and becomes it.
    value = 30..50
    expect(drag.call(60, 100, 140)).to eq(50..70)
    # Two ends at the same place come apart in both directions.
    value = 100..100
    expect(drag.call(199, 100)).to eq(50..100)
    value = 0..0
    expect(drag.call(1, 100)).to eq(0..50)

    ui.frame { |g| g.range_slider("age", 20..25, 10..30, width: 200) }
    rail, chosen, *handles = ui.draw_list.commands.select { |command| command.first == :fill_rect }.map { |command| command.values_at(1, 3) }
    expect([rail, chosen, handles]).to eq([[0, 200], [100, 50], [[99, 3], [149, 3]]])

    ui.frame { |g| expect(g.range_slider("x", 0.25..7, 0.5..2.0)).to eq(0.5..2.0) }
    expect { ui.frame { |g| g.range_slider("x", 1..2, 3..3) } }.to raise_error(ArgumentError, "slider range must increase")
  end

  it "keeps slider labels clear of the previous widget" do
    ui = Twiddle::Context.new
    ui.frame do |g|
      g.button("go")
      g.slider("speed", 1.0, 0.0..2.0)
    end
    label = ui.draw_list.commands.find { |command| command.first == :text && command[1].start_with?("speed") }

    expect(label[3]).to be >= 22
  end

  it "widens a button to its label unless a width is given" do
    ui = Twiddle::Context.new
    label = "Save screenshot as"
    ui.frame { |g| g.button(label); g.button(label, width: 40); g.checkbox(label * 2, false) }
    widths = ui.draw_list.commands.select { |command| command[0] == :fill_rect }.map { |command| command[3] }

    expect(widths).to eq([12 + 6 * label.length, 40, 30 + 12 * label.length])
  end

  it "places same_line after wide widgets" do
    ui = Twiddle::Context.new
    ui.frame do |g|
      g.button("a")
      g.same_line
      g.button("b", width: 150)
      g.same_line
      g.button("c")
      g.slider("d", 1, 0..2, width: 200)
      g.same_line
      g.button("e")
    end
    buttons = ui.draw_list.commands.select { |command| command[0] == :fill_rect && command[4] == 22 }

    expect(buttons.map { |command| command[1, 2] }).to eq([[0, 0], [110, 0], [270, 0], [210, 24]])
  end

  describe "context_menu" do
    let(:ui) { Twiddle::Context.new }
    let(:picked) { [] }

    def press(name, x, y)
      %i[mouse_press mouse_release].map { |type| step({ type: type, x: x, y: y, button: 1, button_name: name }) }.first
    end

    def step(*events)
      result = []
      ui.frame(events: events) do |g|
        %w[first second].each do |row|
          result << "click #{row}" if g.button(row, width: 100, height: 40)
          result << [row, g.context_menu(%i[copy delete]) { |option| picked << option }]
        end
      end
      result - [["first", nil], ["second", nil]]
    end

    def shown
      step
      ui.draw_list.commands.filter_map { |command| command.values_at(1, 2, 3) if command[0] == :text && %w[copy delete].include?(command[1]) }
    end

    it "opens at the pointer for the widget below it and returns the picked option once" do
      expect(press(:right, 30, 60)).to eq([])
      expect(shown.map(&:first)).to eq(%w[copy delete])
      expect(shown.first[1..]).to match([38, be_between(61, 72)])
      expect(press(:left, 40, 90)).to eq([["second", :delete]])
      expect(shown).to eq([])
      expect(picked).to eq([:delete])
    end

    it "stays inside of the image and marks the option under the pointer" do
      step
      ui.render(Tessel::Image.new(100, 200))
      press(:right, 95, 10)
      step({ type: :mouse_move, x: 90, y: 50 })
      list, mark = ui.draw_list.commands.select { |command| command[0] == :fill_rect && [44, 22].include?(command[4]) }.last(2)
      expect([list[1] + list[3], mark[1] + mark[3], mark[2], mark[5]]).to eq([100, 100, list[2] + 22, ui.theme[:button_hover]])
      expect(list[3]).to be > Glyphic.default.text_width("delete") + 8
    end

    it "closes with a click outside, and moves with another right click" do
      press(:right, 30, 10)
      press(:right, 90, 70)
      expect(shown.first[1..]).to match([98, be_between(71, 82)])
      press(:left, 300, 300)
      expect(shown).to eq([])
      press(:right, 30, 10)
      press(:right, 300, 300)
      expect(shown).to eq([])
      expect(picked).to be_empty
    end

    it "clicks widgets only with the left button when the event names it" do
      clicks = %i[middle left right].map do |name|
        %i[mouse_press mouse_release].flat_map { |type| step({ type: type, x: 5, y: 5, button: 1, button_name: name }) }
      end
      expect(clicks).to eq([[], ["click first"], []])
    end
  end

  describe "menu" do
    let(:ui) { Twiddle::Context.new }
    let(:menus) { { "File" => %w[New Save], "Edit" => %w[Undo Redo Clear] } }
    let(:picked) { [] }
    let(:clicks) { [] }

    def step(*events)
      result = nil
      ui.frame(events: events) do |g|
        result = g.menu(menus) { |option| picked << option }
        clicks << :below if g.button("below", width: 200, height: 100)
      end
      result
    end

    def click(x, y)
      [step({ type: :mouse_press, x: x, y: y }), step({ type: :mouse_release, x: x, y: y })]
    end

    def shown
      step
      ui.draw_list.commands.filter_map { |command| command[1] if command[0] == :text } - %w[File Edit below]
    end

    it "opens on a press and returns the picked option once" do
      expect(shown).to eq([])
      expect(click(10, 10)).to eq([nil, nil])
      expect(shown).to eq(%w[New Save])
      expect(click(10, 55)).to eq(["Save", nil])

      expect(shown).to eq([])
      expect(picked).to eq(["Save"])
      expect(clicks).to be_empty
    end

    it "changes to another list when the pointer moves to its name, or a click hits it" do
      click(10, 10)
      step({ type: :mouse_move, x: 60, y: 10 })
      expect(shown).to eq(%w[Undo Redo Clear])
      click(10, 10)
      expect(shown).to eq(%w[New Save])
      click(60, 33 + 44)
      expect(picked).to be_empty
    end

    it "opens no list while the pointer only passes" do
      step({ type: :mouse_move, x: 60, y: 10 })
      expect(shown).to eq([])
    end

    it "closes on a second click and on a click elsewhere" do
      2.times { click(10, 10) }
      expect(shown).to eq([])
      click(10, 10)
      click(400, 300)
      expect(shown).to eq([])
      expect(picked).to be_empty
    end

    it "keeps a list inside the image" do
      ui.render(Tessel::Image.new(90, 200))
      click(60, 10)
      step
      x, width = ui.draw_list.commands.reverse.find { |command| command[0] == :fill_rect && command[4] == 66 }.values_at(1, 3)
      expect(x).to eq(90 - width)
    end
  end

  describe "combo" do
    let(:ui) { Twiddle::Context.new }
    let(:state) { { mode: :flat, clicks: 0 } }

    def step(*events)
      ui.frame(events: events) do |g|
        g.window("panel", x: 0, y: 0, width: 200, height: 60) do
          state[:mode] = g.combo("mode", state[:mode], %i[flat gouraud phong]) { |mode| state[:changed] = mode }
          state[:clicks] += 1 if g.button("below", height: 60)
        end
      end
    end

    def click(x, y)
      step({ type: :mouse_press, x: x, y: y })
      step({ type: :mouse_release, x: x, y: y })
    end

    def option_texts
      step
      ui.draw_list.commands.last(8).filter_map { |command| command[1].to_sym if command[0] == :text } & %i[flat gouraud phong]
    end

    it "selects an option from a list above the other widgets" do
      expect(option_texts).to eq([])
      click(20, 40)
      expect(option_texts).to eq(%i[flat gouraud phong])
      click(20, 40 + 22 * 3)

      expect(state).to eq(mode: :phong, changed: :phong, clicks: 0)
      expect(option_texts).to eq([])
    end

    it "closes without a change when the pointer clicks elsewhere" do
      click(20, 40)
      click(300, 200)

      expect(option_texts).to eq([])
      expect(state).to eq(mode: :flat, clicks: 0)
    end

    it "closes when its button is clicked again or its widget disappears" do
      2.times { click(20, 40) }
      expect(option_texts).to eq([])
      click(20, 40)
      ui.frame { |g| g.label("other") }
      expect(ui.wants_mouse?).to be(false)
      expect(option_texts).to eq([])
    end

    context "when the list does not fit below its button" do
      let(:selection) { { size: 9 } }

      def choose(height, *events, options: (1..20).to_a)
        ui.frame(events: events) do |g|
          g.spacing(100)
          selection[:size] = g.combo("size", selection[:size], options)
        end
        ui.render(Tessel::Image.new(200, height))
        ui.draw_list.commands.select { |command| command[0] == :text }.drop(1).map { |command| [command[1].to_i, command[3] - 5] }
      end

      def open_list(height, **options)
        choose(height, **options)
        choose(height, { type: :mouse_press, x: 20, y: 110 }, **options)
        choose(height, { type: :mouse_release, x: 20, y: 110 }, **options)
        choose(height, **options)
      end

      it "opens upward and shows the selected option" do
        expect(open_list(150)).to eq([[6, 14], [7, 36], [8, 58], [9, 80]])
      end

      it "marks the selected option and the part of the list that is visible" do
        open_list(150)
        choose(150, { type: :mouse_move, x: 20, y: 60 })
        marks = ui.draw_list.commands.select { |command| command[0] == :fill_rect }.group_by(&:last).transform_values { |commands| commands.last.values_at(2, 4) }
        # Four of 20 options are visible, after the first five.
        expect(marks.values_at(*ui.theme.values_at(:accent, :button_hover, :slider))).to eq([[78, 22], [56, 22], [12 + 88 / 4, 88 / 5]])
      end

      it "opens downward when the options fit there" do
        expect(open_list(300, options: [8, 9])).to eq([[8, 124], [9, 146]])
      end

      it "scrolls to the first and the last option" do
        open_list(210)
        choose(210, { type: :mouse_move, x: 20, y: 130 })
        expect(choose(210, { type: :scroll, dy: 100.0 }).map(&:first)).to eq([1, 2, 3, 4])
        expect(choose(210, { type: :scroll, dy: -100.0 }).map(&:first)).to eq([17, 18, 19, 20])

        choose(210, { type: :mouse_press, x: 20, y: 145 })
        expect(selection[:size]).to eq(18)
      end
    end
  end

  describe "list_box" do
    let(:ui) { Twiddle::Context.new }
    let(:state) { { size: 9, changes: [] } }

    def step(*events, options: (1..20).to_a, **window)
      ui.frame(events: events) do |g|
        g.window("panel", x: 0, y: 0, width: 200, height: 122, **window) do
          state[:size] = g.list_box("size", state[:size], options, rows: 4, width: 100) { |size| state[:changes] << size }
          g.label("below")
        end
        yield g if block_given?
      end
    end

    def rows
      ui.draw_list.commands.select { |command| command[0] == :text && command[1].match?(/\A\d+\z/) }.map { |command| [command[1].to_i, command[3] - 5] }
    end

    def below = ui.draw_list.commands.find { |command| command[0, 2] == [:text, "below"] }[3]

    it "shows the selected option at first and selects the option that is clicked" do
      step
      expect(rows).to eq([[6, 32], [7, 54], [8, 76], [9, 98]])
      step({ type: :mouse_press, x: 20, y: 60 })
      step({ type: :mouse_release, x: 20, y: 60 })

      expect(state).to eq(size: 7, changes: [7])
      expect(rows.map(&:first)).to eq([6, 7, 8, 9])
      expect(ui.wants_mouse?).to be(true)
    end

    it "scrolls from the first to the last option without moving its window" do
      step
      position = below
      wheel = ->(dy) { step({ type: :mouse_move, x: 20, y: 60 }, { type: :scroll, dy: dy }) }
      wheel.call(1000)
      expect(rows).to eq([[1, 32], [2, 54], [3, 76], [4, 98]])
      wheel.call(-1000)
      expect(rows.map(&:first)).to eq([17, 18, 19, 20])
      wheel.call(-1000)
      expect(below).to eq(position)

      step({ type: :mouse_move, x: 150, y: 60 }, { type: :scroll, dy: -1000 })
      step
      expect(below).to be < position
      expect(rows.map(&:first)).to eq([17, 18, 19, 20])
    end

    it "leaves the wheel to its window when every option fits" do
      step(options: [1, 2])
      position = below
      step({ type: :mouse_move, x: 20, y: 60 }, { type: :scroll, dy: -1000 }, options: [1, 2])
      step(options: [1, 2])
      expect(below).to be < position
      expect(rows.length).to eq(2)
    end

    it "ignores clicks on empty rows and behind other windows, and accepts a shorter list" do
      step({ type: :mouse_press, x: 20, y: 90 }, options: [1, 2])
      expect(state).to eq(size: 9, changes: [])
      step(options: [])
      expect(rows).to eq([])

      cover = ->(g) { g.window("cover", x: 0, y: 0, width: 200, height: 122) {} }
      step(&cover)
      step({ type: :mouse_press, x: 20, y: 60 }, { type: :scroll, dy: 5 }, &cover)
      expect(state).to eq(size: 9, changes: [])
      expect { ui.frame { |g| g.list_box("none", 1, [1], rows: 0) } }.to raise_error(ArgumentError, "list box rows must be positive")
    end
  end

  it "places text by the height of its font" do
    tall = Class.new(SimpleDelegator) { def ascent = 14; def line_height = 18 }.new(Glyphic.default)
    large = Class.new(SimpleDelegator) { def ascent = 30; def line_height = 40 }.new(Glyphic.default)
    [[Glyphic.default, 22], [tall, 22], [large, 44]].each do |font, row|
      ui = Twiddle::Context.new(font: font)
      value, span = 0, 0..10
      draw = lambda do |*events|
        ui.frame(events: events) do |g|
          g.button("button")
          value = g.slider("slider", value, 0..10)
          span = g.range_slider("range", span, 0..10)
          g.label("below")
        end
      end
      draw.call
      commands = ui.draw_list.commands
      top = commands.select { |command| command[0] == :text }.to_h { |command| [command[1][/\A[a-z]+/], command[3]] }
      bars = commands.select { |command| command[0] == :fill_rect && command[4] == 4 }.map { |command| command[2] }.uniq
      button = commands.find { |command| command[0] == :fill_rect }
      expect(button[4]).to eq(row)
      baseline = top["button"] - button[2] + font.ascent
      expect(baseline - font.glyph("H").bearing_y / 2.0).to be_within(1).of(row / 2)
      expect(bars.length).to eq(2)
      expect(bars[0]).to be_between(top["slider"] + font.line_height, top["range"] - 4)
      expect(bars[1]).to be_between(top["range"] + font.line_height, top["below"] - 4)

      draw.call({ type: :mouse_press, x: 80, y: bars[0] + 3 })
      expect(value).to be_positive
    end
  end

  describe "tabs" do
    let(:ui) { Twiddle::Context.new }
    let(:changes) { [] }

    def step(tab, *events, options: %w[Scene Camera Stats], width: 300)
      ui.frame(events: events) do |g|
        g.window("panel", x: 0, y: 0, width: width, height: 200) do
          tab = g.tabs("view", tab, options) { |name| changes << name }
          g.label("below")
        end
      end
      tab
    end

    def placed(*names)
      ui.draw_list.commands.select { |command| command[0] == :text && names.include?(command[1]) }.map { |command| command[1, 3] }
    end

    it "returns the clicked tab and marks it" do
      expect(step("Scene")).to eq("Scene")
      expect(placed("Scene", "Camera", "Stats", "below")).to eq([["Scene", 16, 37], ["Camera", 64, 37], ["Stats", 118, 37], ["below", 8, 58]])
      step("Scene", { type: :mouse_press, x: 70, y: 40 })
      expect(step("Scene", { type: :mouse_release, x: 70, y: 40 })).to eq("Camera")
      expect(changes).to eq(["Camera"])

      image = ui.render(Tessel::Image.new(300, 200))
      accent = ui.theme[:accent]
      expect([image[20, 51], image[70, 51], image[130, 51]].map { |color| color == accent }).to eq([false, true, false])
    end

    it "falls back to the first tab when the selected one is missing" do
      expect(step(nil)).to eq("Scene")
      expect(step("Camera", options: %w[Scene Stats])).to eq("Scene")
      expect(changes).to eq(%w[Scene Scene])
      expect(step("Camera", options: [])).to be_nil
    end

    it "wraps tabs that do not fit in the window" do
      step("Scene", width: 130)
      expect(placed("Scene", "Camera", "Stats", "below")).to eq([["Scene", 16, 37], ["Camera", 64, 37], ["Stats", 16, 61], ["below", 8, 82]])
      step("Scene", { type: :mouse_press, x: 20, y: 60 }, width: 130)
      expect(step("Scene", { type: :mouse_release, x: 20, y: 60 }, width: 130)).to eq("Stats")
    end

    it "keeps tab groups with equal names apart" do
      ui = Twiddle::Context.new(debug: true)
      expect { ui.frame { |g| 2.times { |index| g.tabs("group #{index}", "A", %w[A B]) } } }.not_to raise_error
    end
  end

  it "calls on_close for a click on the button in the title" do
    [false, true].each do |modal|
      ui = Twiddle::Context.new
      open = true
      closed = 0
      draw = lambda do |*events|
        ui.frame(events: events) do |g|
          g.window("Help", x: 10, y: 10, width: 200, height: 80, modal: modal, on_close: -> { open = false; closed += 1 }) { g.label("text") } if open
        end
      end
      draw.call
      # The button that folds the window has moved to the left.
      draw.call({ type: :mouse_press, x: 182, y: 20 })
      draw.call({ type: :mouse_release, x: 182, y: 20 })
      expect([open, ui.layout["Help"]["collapsed"]]).to eq([true, !modal])
      draw.call({ type: :mouse_press, x: 200, y: 20 })
      expect([open, closed, ui.layout["Help"].values_at("x", "y")]).to eq([false, 1, [10, 10]])
      draw.call({ type: :mouse_release, x: 200, y: 20 })
      expect([closed, ui.draw_list.commands]).to eq([1, []])
    end
  end

  it "does not close a window behind another one" do
    ui = Twiddle::Context.new
    closed = false
    draw = lambda do |*events|
      ui.frame(events: events) do |g|
        g.window("Back", x: 10, y: 10, on_close: -> { closed = true }) {}
        g.window("Front", x: 100, y: 0) {}
      end
    end
    draw.call
    draw.call({ type: :mouse_press, x: 240, y: 20 })
    expect(closed).to be(false)
  end

  it "ends indent and push_id after their block" do
    ui = Twiddle::Context.new
    ids = []
    ui.frame do |g|
      g.indent(15) { |inner| inner.label("a") }
      g.label("b")
      2.times { |index| g.push_id(index) { g.button("same"); ids << g.instance_variable_get(:@ids).id("same") } }
      expect { g.indent(9) { raise "stop" } }.to raise_error("stop")
      g.label("c")
    end
    left = ui.draw_list.commands.select { |command| command.first == :text }.to_h { |command| command[1, 2] }
    expect(left.values_at("a", "b", "c")).to eq([left["b"] + 15, left["b"], left["b"]])
    expect(ids.uniq.length).to eq(2)
  end

  it "returns to the left margin after same_line" do
    ui = Twiddle::Context.new
    ui.frame do |g|
      g.button("a")
      g.same_line
      g.button("b")
      g.same_line
      g.button("c")
      g.indent(5)
      g.button("d")
      g.button("e")
    end
    buttons = ui.draw_list.commands.select { |command| command.first == :fill_rect }

    expect(buttons.map { |command| command[1, 2] }).to eq([[0, 0], [110, 0], [220, 0], [5, 24], [5, 48]])
  end

  describe "columns" do
    let(:ui) { Twiddle::Context.new }

    def draw(*events, width: 216, &block)
      ui.frame(events: events) { |g| g.window("w", x: 0, y: 0, width: width, height: 200, &block) }
    end

    def texts
      ui.draw_list.commands.filter_map { |name, value, x, y| [value, x, y] if name == :text }.drop(1)
    end

    it "places cells in rows below the tallest cell and returns to the margin" do
      draw do |g|
        g.columns([40, nil, nil]) do
          %w[a b c].each { |name| g.label(name); g.label("b2") if name == "b"; g.next_column }
          g.label("d")
        end
        g.label("after")
      end

      # The two columns without a width share 200 - 40 - 2 * 8 pixels.
      expect(texts).to eq([["a", 8, 30], ["b", 56, 30], ["b2", 56, 54], ["c", 136, 30], ["d", 8, 78], ["after", 8, 102]])
    end

    it "fits default widths to the column, so that a slider reaches its maximum" do
      value = 0.0
      cells = ->(g) { g.columns([50, 50]) { g.next_column; value = g.slider("##v", value, 0.0..1.0) } }
      draw({ type: :mouse_press, x: 70, y: 35 }, &cells)
      draw({ type: :mouse_move, x: 66 + 50, y: 35 }, &cells)

      expect(value).to eq(1.0)
      expect(texts.map(&:first)).to eq(["1.0"])
    end

    it "keeps a wide widget from drawing and clicking in the next column" do
      clicked = []
      cells = ->(g) { g.columns([50, 50]) { clicked << :wide if g.button("wide", width: 100); g.next_column; clicked << :next if g.button("next", width: 50) } }
      draw({ type: :mouse_press, x: 70, y: 40 }, &cells)
      draw({ type: :mouse_release, x: 70, y: 40 }, &cells)
      image = ui.render(Tessel::Image.new(216, 200))

      expect(clicked).to eq([:next])
      expect([image[57, 50], image[60, 50]]).to eq([ui.theme[:button], ui.theme[:window]])
    end

    it "nests, and leaves the window usable after an error" do
      draw { |g| g.columns(2) { g.next_column; g.columns(2) { g.label("a"); g.next_column; g.label("b") }; g.label("c") } }
      expect(texts).to eq([["a", 112, 30], ["b", 164, 30], ["c", 112, 54]])

      draw do |g|
        g.columns(2) { g.next_column; raise "failed" }
      rescue RuntimeError
        g.label("after")
      end
      expect(texts).to eq([["after", 8, 30]])
    end

    it "rejects wrong widths and calls outside of columns" do
      [0, [], [10, 0]].each { |widths| expect { draw { |g| g.columns(widths) {} } }.to raise_error(ArgumentError, /positive widths/) }
      expect { ui.frame { |g| g.columns(2) {} } }.to raise_error(ArgumentError, /need a window/)
      expect { draw(&:next_column) }.to raise_error(Twiddle::Error, /next_column/)
      ui.frame { |g| g.columns([20, 20]) { g.next_column; g.label("a") } }
      expect(ui.draw_list.commands).to include([:text, "a", 28, 0, ui.theme[:text]])
    end
  end

  it "scales plots with a small range and skips non-finite values" do
    ui = Twiddle::Context.new
    ui.frame { |g| g.plot_lines("small", [0.0, 0.5, Float::NAN, 0.5, 0.0], width: 40, height: 20) }
    lines = ui.draw_list.commands.select { |command| command.first == :line }

    expect(lines.map { |command| command[1, 4] }).to eq([[0, 20.0, 10, 0.0], [30, 0.0, 40, 20.0]])
  end

  it "does not hide errors raised by a numeric input block" do
    ui = Twiddle::Context.new
    ui.frame(events: [{ type: :mouse_press, x: 5, y: 5 }]) { |g| g.input_number("n", 1, range: 0..100) }

    expect do
      ui.frame(events: [{ type: :key_press, char: "2" }]) { |g| g.input_number("n", 1, range: 0..100) { raise ArgumentError, "mine" } }
    end.to raise_error(ArgumentError, "mine")
  end

  it "draws images in their proportions, inside of the window, and with transparent parts" do
    source = Tessel::Image.new(20, 10, fill: [200, 0, 0, 255])
    source.fill_rect(10, 0, 10, 10, [0, 0, 0, 0])
    panel = lambda do |options|
      ui = Twiddle::Context.new
      ui.frame { |g| g.window("w", x: 0, y: 0, width: 60, height: 60) { g.image(source, **options); g.label("below") } }
      Tessel::Image.new(100, 100).tap { |canvas| ui.render(canvas) }
    end
    red = lambda do |canvas|
      places = (0...10_000).select { |index| canvas[index % 100, index / 100] == [200, 0, 0, 255] }
      places.empty? ? nil : [places.map { |index| index % 100 }.minmax, places.map { |index| index / 100 }.minmax].map { |first, last| last - first + 1 }
    end

    expect(red.call(panel.call({}))).to eq([10, 10])
    expect(red.call(panel.call({ width: 40 }))).to eq([20, 20])
    expect(red.call(panel.call({ height: 5 }))).to eq([5, 5])
    expect(red.call(panel.call({ width: 40, height: 200 })).last).to be < 60
    source = Tessel::Image.new(400, 10, fill: [200, 0, 0, 255])
    expect(red.call(panel.call({}))).to eq([44, 1])
    expect { panel.call({ width: 0 }) }.to raise_error(ArgumentError, /positive/)
    source = "photo.png"
    expect { panel.call({}) }.to raise_error(TypeError, /Tessel::Image, got String/)
  end

  it "draws every window, not only the first" do
    ui = Twiddle::Context.new
    ui.frame do |g|
      g.window("left", x: 0, width: 40, height: 60) { g.label("a") }
      g.window("right", x: 50, width: 40, height: 60) { g.progress_bar(1.0, width: 20) }
    end
    image = Tessel::Image.new(100, 80)
    ui.render(image)

    expect(image[52, 12]).to eq([54, 60, 78, 255])
    expect(image[60, 42]).to eq([90, 180, 120, 255])
  end

  it "stops a hidden window from blocking the windows below it" do
    ui = Twiddle::Context.new
    clicked = nil
    draw = lambda do |events, dialog|
      ui.frame(events: events) do |g|
        g.window("panel") { clicked = g.button("go") }
        g.window("dialog") { g.label("wait") } if dialog
      end
    end

    draw.call([], true)
    draw.call([], false)
    draw.call([{ type: :mouse_press, x: 20, y: 45 }, { type: :mouse_release, x: 20, y: 45 }], false)
    expect(clicked).to be(true)
  end

  it "shrinks a collapsed window to its title bar" do
    ui = Twiddle::Context.new
    clicked = nil
    draw = lambda do |events|
      ui.frame(events: events) do |g|
        g.window("back") { clicked = g.button("go") }
        g.window("front") { g.label("body") }
      end
    end

    draw.call([])
    draw.call([{ type: :mouse_press, x: 240, y: 15 }, { type: :mouse_release, x: 240, y: 15 }])
    draw.call([{ type: :mouse_press, x: 20, y: 45 }, { type: :mouse_release, x: 20, y: 45 }])
    expect(clicked).to be(true)
  end

  it "scrolls only the front window under the pointer" do
    ui = Twiddle::Context.new
    draw = lambda do |events|
      ui.frame(events: events) do |g|
        %w[back front].each { |title| g.window(title, height: 60) { 5.times { |index| g.button("#{title} #{index}") } } }
      end
    end

    draw.call([{ type: :mouse_move, x: 30, y: 50 }])
    draw.call([{ type: :scroll, dy: -1 }])
    top = ->(text) { ui.draw_list.commands.find { |command| command.first == :text && command[1] == text }[3] }
    expect(top.call("back 0") - top.call("front 0")).to eq(20)
  end

  it "claims the mouse anywhere over a window" do
    ui = Twiddle::Context.new
    ui.frame(events: [{ type: :mouse_move, x: 200, y: 180 }]) { |g| g.window("panel") { g.label("ready") } }
    expect(ui.wants_mouse?).to be(true)
    ui.frame(events: [{ type: :mouse_move, x: 400, y: 180 }]) { |g| g.window("panel") { g.label("ready") } }
    expect(ui.wants_mouse?).to be(false)
  end

  describe "mouse ownership" do
    let(:ui) { Twiddle::Context.new }
    let(:state) { { shade: 1 } }

    def owners(*steps)
      steps.map do |type, x, y, button = 0|
        events = type ? [{ type: type, x: x, y: y, button: button }] : []
        ui.frame(events: events) do |g|
          g.window("panel", width: 100, height: 60) { state[:shade] = g.combo("c", state[:shade], [*1..6], width: 80) }
        end
        ui.wants_mouse?
      end
    end

    it "leaves a drag that starts outside to the program while it crosses a window" do
      expect(owners([:mouse_press, 200, 200, 2], [:mouse_move, 50, 60], [:mouse_release, 50, 60, 2], [nil])).to eq([false, false, false, true])
    end

    it "keeps a drag that starts on a window until the button is released" do
      expect(owners([:mouse_press, 50, 65], [:mouse_move, 200, 200], [:mouse_release, 200, 200], [nil])).to eq([true, true, true, false])
    end

    it "keeps the click on a list item outside the window" do
      clicks = [[:mouse_press, 30, 50], [:mouse_release, 30, 50], [:mouse_press, 30, 130], [:mouse_release, 30, 130], [nil]]
      expect(owners(*clicks)).to eq([true, true, true, true, false])
      expect(state[:shade]).to eq(4)
    end

    it "forgets a drag when the window loses focus" do
      expect(owners([:mouse_press, 200, 200], [:blur], [:mouse_move, 50, 60])).to eq([false, false, true])
    end

    it "answers for a position that the pointer has not reached" do
      scaled = Twiddle::Context.new(scale: 2)
      scaled.frame do |g|
        g.window("panel", width: 100, height: 60) { nil }
        g.button("go", width: 40)
      end

      expect([[30, 30], [215, 130], [230, 30], [10, 10], [90, 10]].map { |point| scaled.wants_mouse_at?(*point) }).to eq([true, true, false, true, false])
    end
  end

  it "blends a translucent window with every row of the scene" do
    [->(x, y) { [x / 30 * 40, y / 7 * 9, 90, 255] }, ->(x, y) { [x * 2, y * 2, x ^ y, 255 - x] }].each do |scene|
      image = Tessel::Image.new(120, 100)
      100.times { |y| 120.times { |x| image[x, y] = scene.call(x, y) } }
      expected = image.dup.fill_rect(20, 32, 90, 58, [32, 36, 48, 240], blend: :alpha)
      ui = Twiddle::Context.new
      ui.frame { |g| g.window("", x: 20, y: 10, width: 90, height: 80) { nil } }
      ui.render(image)

      # The last rows of the window also hold the mark for resizing.
      area = ->(source) { source.crop(20, 32, 90, 48).bytes }
      expect(area[image] == area[expected]).to be(true)
    end
  end

  it "draws text that changes, moves, or repeats like a new context" do
    text = +"one"
    render = lambda do |ui, width|
      ui.frame { |g| g.window("w#{width}", width: width) { g.label(text); g.label("fixed"); g.label(" ") } }
      ui.render(Tessel::Image.new(200, 120)).bytes
    end
    ui = Twiddle::Context.new
    render.call(ui, 180)
    [-> {}, -> { text << " two" }, -> { ui.theme(text: "#ff0000") }, -> { text.replace("one") }].each do |change|
      change.call
      [180, 40].each { |width| expect(render.call(ui, width)).to eq(render.call(Twiddle::Context.new(theme: ui.theme), width)) }
    end
  end

  it "draws tooltips above windows without clipping them" do
    ui = Twiddle::Context.new(theme: { tooltip: [1, 2, 3] })
    2.times do
      ui.frame(events: [{ type: :mouse_move, x: 60, y: 45 }]) do |g|
        g.window("panel", width: 70, height: 60) do
          g.button("go")
          g.tooltip("details", delay: 0)
        end
        g.window("other", x: 90, height: 60) { g.label("other") }
      end
    end
    image = Tessel::Image.new(200, 100)
    ui.render(image)

    expect(image[72, 60]).to eq([1, 2, 3, 255])
    expect(image[105, 60]).to eq([1, 2, 3, 255])
  end

  it "brings a clicked window to the front" do
    ui = Twiddle::Context.new
    draw = lambda do |events|
      ui.frame(events: events) do |g|
        g.window("back", x: 10, y: 10, width: 120, height: 70) { g.label("back") }
        g.window("front", x: 80, y: 10, width: 120, height: 70) { g.label("front") }
      end
    end

    draw.call([])
    draw.call([{ type: :mouse_press, x: 20, y: 15 }])
    windows = ui.draw_list.commands.select { |command| command.first == :fill_rect && command[3] == 120 && command[4] == 70 }
    expect(windows.last[1]).to eq(10)
    draw.call([])
    windows = ui.draw_list.commands.select { |command| command.first == :fill_rect && command[3] == 120 && command[4] == 70 }
    expect(windows.last[1]).to eq(10)
  end

  it "keeps the front window in control when title bars overlap" do
    ui = Twiddle::Context.new
    draw = lambda do |events|
      ui.frame(events: events) do |g|
        g.window("back", x: 10, y: 10, width: 120, height: 70) { g.label("back") }
        g.window("front", x: 80, y: 10, width: 120, height: 70) { g.label("front") }
      end
    end

    draw.call([])
    draw.call([{ type: :mouse_press, x: 90, y: 15 }])
    windows = ui.draw_list.commands.select { |command| command.first == :fill_rect && command[3] == 120 && command[4] == 70 }
    expect(windows.map { |command| command[1] }).to eq([10, 80])
  end

  it "collapses a window from its title bar control" do
    ui = Twiddle::Context.new
    draw = lambda do |events|
      ui.frame(events: events) { |g| g.window("panel", width: 120) { g.label("body") } }
    end

    draw.call([])
    expect(ui.draw_list.commands.any? { |command| command[1] == "body" }).to be(true)
    draw.call([{ type: :mouse_press, x: 115, y: 15 }])
    expect(ui.draw_list.commands.any? { |command| command[1] == "body" }).to be(false)
    draw.call([])
    expect(ui.draw_list.commands.any? { |command| command[1] == "body" }).to be(false)
  end

  it "attaches to an rbgl-like window" do
    window = Struct.new(:width, :height, :events, :pixels) do
      def poll_events_raw = events
      def set_pixels(value) = self.pixels = value
    end.new(32, 24, [], nil)
    gui = Twiddle::RBGL.attach(window)
    gui.frame(events: []) { |g| g.window("x") { g.label("ready") } }
    image = gui.render_to

    expect([gui.wants_mouse?, gui.wants_keyboard?]).to eq([false, false])
    expect(image.width).to eq(32)
    expect(window.pixels.bytesize).to eq(32 * 24 * 4)
  end

  it "tells two quick clicks in an rbgl window from two slow ones" do
    now = 100.0
    allow(Process).to receive(:clock_gettime).and_return(now)
    typed = [0.05, 2].map do |pause|
      gui = Twiddle::RBGL.attach(Struct.new(:width, :height).new(200, 50))
      text = "one two"
      click = %i[mouse_press mouse_release].map { |type| [{ type: type, x: 5, y: 5 }] }
      [*click, *click, [{ type: :key_press, char: "-" }]].each do |events|
        allow(Process).to receive(:clock_gettime).and_return(now += pause)
        gui.frame(events: events) { |g| text = g.input_text("a", text) }
      end
      text
    end
    expect(typed).to eq(["- two", "-one two"])
  end

  it "shares the clipboard of an rbgl window only if the window has one" do
    window_class = Struct.new(:clipboard_text, :available) do
      def clipboard_available? = available
    end
    pasted = [true, false].map do |available|
      gui = Twiddle::RBGL.attach(window_class.new("shared", available))
      text = ""
      events = [{ type: :mouse_press, x: 5, y: 5 }, { type: :key_press, key: :v, modifiers: [:control] }]
      gui.frame(events: events) { |g| text = g.input_text("a", text) }
      text
    end

    expect(pasted).to eq(["shared", ""])
  end

  it "wraps Japanese text areas at allowed places" do
    ui = Twiddle::Context.new
    text = "光源がありません。「追加」を押すか、Rubyで明るくしてください。\n次の行です。"
    (60..200).step(20) do |width|
      ui.frame { |g| g.text_area("##notes", text, rows: 20, width: width) }
      lines = ui.draw_list.commands.select { |command| command.first == :text }.map { |command| command[1] }
      expect(lines.join).to eq(text.delete("\n"))
      expect(lines.grep(/\A[。、」]|「\z/)).to eq([])
      expect(lines.grep(/Ruby/).length).to eq(1)
    end
  end

  it "wraps labels, colors them, and makes room for every line" do
    ui = Twiddle::Context.new
    image = Tessel::Image.new(220, 220)
    text = "The scene has no light. Add one, or raise the ambient light."
    draw = lambda do |disabled: false, **options|
      ui.frame { |g| g.window("w", x: 0, y: 0, width: 160, height: 200) { g.disabled(disabled) { g.label(text, **options) }; g.label("next") } }
      ui.render(image)
      ui.draw_list.commands.select { |command| command.first == :text }.drop(1)
    end

    plain = draw.call
    wrapped = draw.call(wrap: true, color: "#ff8000")
    lines = wrapped.first[1].split("\n")
    expect([plain.first[1], lines.join(" "), wrapped.first.last]).to eq([text, text, [255, 128, 0, 255]])
    expect(lines.length).to be > 1
    expect(lines.map { |line| Glyphic.default.measure(line).first }.max).to be <= 144
    expect(wrapped.last[3] - plain.last[3]).to eq((lines.length - 1) * Glyphic.default.line_height)
    text = "光源がありません。明るさを上げるか、光源を足してください。"
    expect(draw.call(wrap: true).first[1].split("\n").drop(1)).to all(match(/\A[^。、]/))
    expect(draw.call(color: "#ff8000", disabled: true).first.last).not_to eq([255, 128, 0, 255])
  end

  it "keeps tooltips inside of the image" do
    ui = Twiddle::Context.new(theme: { tooltip: [1, 2, 3] })
    image = Tessel::Image.new(200, 100)
    tip = "Writes the picture into a file and closes the window when it is done."
    box = lambda do |x, y, text|
      3.times do
        ui.frame(events: [{ type: :mouse_move, x:, y: }]) { |g| g.window("w", x: 0, y: 0, width: 200, height: 100) { 3.times { |row| g.button("b#{row}", width: 180); g.tooltip(text, delay: 0) } } }
        image.clear([0, 0, 0, 255])
        ui.render(image)
      end
      places = image.bytes.unpack("N*").each_index.select { |place| image[place % 200, place / 200] == [1, 2, 3, 255] }.map { |place| place.divmod(200) }
      [places.map(&:last).minmax, places.map(&:first).minmax]
    end

    expect(box.call(20, 40, "short").map(&:first)).to eq([28, 48])
    (left, right), (top, bottom) = box.call(180, 90, tip)
    expect([left, right, top, bottom]).to match([be >= 0, 199, be > 20, be < 90])
  end

  it "shows tooltips only after the hover delay" do
    ui = Twiddle::Context.new
    draw_tooltip = lambda do |delta|
      ui.frame(events: [{ type: :mouse_move, x: 20, y: 40 }], delta_time: delta) do |g|
        g.window("x") do
          g.button("go")
          g.tooltip("details", delay: 0.5)
        end
      end
    end

    draw_tooltip.call(0.25)
    expect(ui.draw_list.commands.any? { |command| command.first == :text && command[1] == "details" }).to be(false)
    draw_tooltip.call(0.25)
    expect(ui.draw_list.commands.any? { |command| command.first == :text && command[1] == "details" }).to be(false)
    draw_tooltip.call(0.25)
    expect(ui.draw_list.commands.any? { |command| command.first == :text && command[1] == "details" }).to be(true)
    expect { ui.frame(delta_time: -1) {} }.to raise_error(ArgumentError)
    expect { ui.frame(delta_time: Float::NAN) {} }.to raise_error(ArgumentError)
    expect { ui.frame(delta_time: Float::INFINITY) {} }.to raise_error(ArgumentError)
    expect { ui.frame { |g| g.tooltip("details", delay: -1) } }.to raise_error(ArgumentError)
  end

  it "shows only the tooltip of the widget under the mouse" do
    draw = lambda do |x, y|
      ui = Twiddle::Context.new
      tips = nil
      2.times do
        ui.frame(events: [{ type: :mouse_move, x: x, y: y }]) do |g|
          tips = []
          g.button("a")
          tips << g.tooltip("a", delay: 0)
          g.button("b")
          g.button("c")
          tips << g.tooltip("c", delay: 0)
          g.color_edit("d", [1, 2, 3])
          tips << g.tooltip("d", delay: 0)
          g.tabs("e", "one", %w[one two])
          tips << g.tooltip("e", delay: 0)
        end
      end
      tips
    end

    expect(draw.call(10, 10)).to eq([true, false, false, false])
    expect(draw.call(10, 32)).to eq([false, false, false, false])
    expect(draw.call(10, 54)).to eq([false, true, false, false])
    expect(draw.call(10, 72)).to eq([false, false, true, false])
    expect(draw.call(10, 150)).to eq([false, false, false, true])
  end

  it "scrolls window content and clips it to the body" do
    ui = Twiddle::Context.new
    draw = lambda do |events = []|
      ui.frame(events: events) do |g|
        g.window("scroll", height: 60) { 4.times { |index| g.button("item #{index}") } }
      end
    end

    draw.call
    image = Tessel::Image.new(140, 100)
    ui.render(image)
    expect(image[20, 85]).to eq([0, 0, 0, 0])

    draw.call([{ type: :scroll, x: 20, y: 50, dy: -2 }])
    ui.render(image.clear([0, 0, 0, 0]))
    expect(image[20, 45]).to eq([62, 70, 90, 255])
    expect(image[20, 75]).to eq([0, 0, 0, 0])

    clicked = nil
    ui.frame(events: [{ type: :mouse_press, x: 20, y: 75 }]) do |g|
      g.window("scroll", height: 60) { clicked = g.button("outside") }
    end
    expect(clicked).to be(false)
  end

  it "can reject duplicate widget IDs in debug mode" do
    ui = Twiddle::Context.new(debug: true)
    expect do
      ui.frame { |g| g.window("x") { g.button("same"); g.button("same") } }
    end.to raise_error(Twiddle::Error, /duplicate widget id/)
  end

  it "scales rendering and input coordinates together" do
    ui = Twiddle::Context.new(scale: 2)
    clicked = []
    ui.frame(events: [{ type: :mouse_press, x: 40, y: 84 }]) do |g|
      clicked << g.window("scaled") { g.button("go") }
    end
    image = Tessel::Image.new(300, 200)
    ui.render(image)
    expect(image[20, 20]).to eq([54, 60, 78, 255])
    ui.frame(events: [{ type: :mouse_release, x: 40, y: 84 }]) { |g| clicked << g.window("scaled") { g.button("go") } }
    expect(clicked).to eq([false, true])
  end

  it "rejects an infinite UI scale" do
    expect { Twiddle::Context.new(scale: Float::INFINITY) }.to raise_error(ArgumentError, /finite/)
  end

  it "edits bounded numeric values through keyboard input" do
    ui = Twiddle::Context.new
    value = 1.0
    ui.frame(events: [{ type: :mouse_press, x: 20, y: 40 }]) { |g| g.window("number") { value = g.input_number("amount", value, range: 0.0..10.0) } }
    ui.frame(events: [{ type: :key_press, key: :backspace }, { type: :key_press, key: :backspace }, { type: :key_press, key: :backspace }, { type: :key_press, char: "7" }]) do |g|
      g.window("number") { value = g.input_number("amount", value, range: 0.0..10.0) }
    end
    expect(value).to eq(7.0)
  end

  it "opens numeric slider input with a control click" do
    ui = Twiddle::Context.new
    value = 1.0
    ui.frame(events: [{ type: :mouse_press, x: 20, y: 40, modifiers: [:control] }]) do |g|
      g.window("slider") { value = g.slider("amount", value, 0.0..10.0) }
    end
    ui.frame(events: [{ type: :key_press, key: :backspace }, { type: :key_press, key: :backspace }, { type: :key_press, key: :backspace }, { type: :key_press, char: "8" }]) do |g|
      g.window("slider") { value = g.slider("amount", value, 0.0..10.0) }
    end
    expect(value).to eq(8.0)
  end

  it "leaves out what a scrolled window hides, but not what it cuts off" do
    ui = Twiddle::Context.new
    texts = lambda do |*events|
      ui.frame(events: events) { |g| g.window("list", x: 0, y: 0, width: 200, height: 122) { 500.times { |row| g.label("row #{row}") } } }
      ui.draw_list.commands.filter_map { |name, value| value if name == :text } - ["list"]
    end

    expect(texts.call).to start_with("row 0", "row 1", "row 2", "row 3").and(satisfy { |rows| rows.length < 8 })
    texts.call({ type: :mouse_move, x: 20, y: 60 }, { type: :scroll, dy: -120 })
    expect(texts.call).to include(*(100..103).map { |row| "row #{row}" }).and(satisfy { |rows| rows.length < 8 })
  end

  it "rounds a number to a decimal step without extra digits" do
    typed = lambda do |value, text, **options|
      ui = Twiddle::Context.new
      ui.frame(events: [{ type: :mouse_press, x: 5, y: 5 }]) { |g| g.input_number("n", value, **options) }
      events = [{ type: :key_press, key: :a, modifiers: [:control] }, *text.chars.map { |char| { type: :key_press, char: char } }]
      ui.frame(events: events) { |g| value = g.input_number("n", value, **options) }
      value
    end

    expect(typed.(1.0, "1.15", range: 0.0..5.0, step: 0.05)).to eql(1.15)
    expect(typed.(1.0, "0.32", range: 0.0..5.0, step: 0.1)).to eql(0.3)
    expect(typed.(1.0, "7", range: 0.0..20.0, step: 5)).to eql(5.0)
    expect(typed.(10, "7", range: 0..100, step: 5)).to eql(5)
  end

  describe "modal window" do
    let(:ui) { Twiddle::Context.new }
    let(:clicked) { [] }
    let(:state) { { asking: true, name: "" } }

    def draw(*events)
      ui.frame(events: events) do |g|
        g.button("loose", width: 60) { clicked << :loose }
        g.window("Back", x: 0, y: 30, width: 300, height: 160) do
          g.button("behind", width: 280, height: 120) { clicked << :behind }
          state[:name] = g.input_text("##name", state[:name])
        end
        if state[:asking]
          g.window("Sure?", width: 120, height: 60, modal: true) do
            g.button("yes", width: 60) do
              clicked << :yes
              state[:asking] = false
            end
          end
        end
      end
    end

    def click(x, y)
      draw({ type: :mouse_press, x: x, y: y })
      draw({ type: :mouse_release, x: x, y: y })
    end

    def pixel(x, y)
      image = Tessel::Image.new(300, 200, fill: "#ffffff")
      ui.render(image)
      image[x, y]
    end

    before do
      ui.render(Tessel::Image.new(300, 200))
      draw
    end

    it "opens in the center, in front of a shaded background" do
      expect(pixel(299, 199)[0]).to be_between(100, 150)
      expect(pixel(200, 124)).to eq(pixel(95, 124))
      state[:asking] = false
      draw
      expect(pixel(299, 199)).to eq([255, 255, 255, 255])
    end

    it "blocks everything behind it until it is gone" do
      [[20, 10], [20, 70], [280, 70], [20, 35]].each { |x, y| click(x, y) }
      expect(clicked).to eq([])

      click(110, 110)
      expect(clicked).to eq([:yes])
      draw
      [[20, 10], [20, 70]].each { |x, y| click(x, y) }
      expect(clicked).to eq(%i[yes loose behind])
    end

    it "takes the keyboard from a field and the mouse from the program" do
      state[:asking] = false
      2.times { draw }
      click(20, 188)
      draw({ type: :key_press, key: :a, char: "a" })
      expect([state[:name], ui.wants_mouse_at?(299, 5)]).to eq(["a", false])

      state[:asking] = true
      draw
      draw({ type: :key_press, key: :b, char: "b" })
      draw({ type: :key_press, key: :tab, char: "\t" }, { type: :key_press, key: :c, char: "c" })
      expect([state[:name], ui.wants_mouse_at?(299, 5), ui.wants_keyboard?]).to eq(["a", true, true])
    end

    it "opens lists of its own and moves by its title" do
      choice = "one"
      dialog = lambda do |*events|
        ui.frame(events: events) { |g| g.window("Pick", width: 120, height: 60, modal: true) { choice = g.combo("##pick", choice, %w[one two], width: 90) } }
      end
      2.times { dialog.call }
      dialog.call({ type: :mouse_press, x: 110, y: 110 })
      dialog.call({ type: :mouse_release, x: 110, y: 110 })
      dialog.call({ type: :mouse_press, x: 110, y: 155 })
      expect(choice).to eq("two")
      dialog.call({ type: :mouse_release, x: 110, y: 155 })

      dialog.call({ type: :mouse_press, x: 110, y: 75 })
      dialog.call({ type: :mouse_move, x: 60, y: 15 })
      expect(ui.draw_list.commands).to include([:fill_rect, 40, 10, 120, 22, [54, 60, 78, 255]])
    end
  end

  describe "disabled" do
    let(:ui) { Twiddle::Context.new(debug: true) }

    def draw(*events, disabled: true, &block)
      ui.frame(events: events) { |g| g.window("w", x: 0, y: 0, width: 300, height: 300) { g.disabled(disabled) { block.call(g) } } }
    end

    it "ignores the mouse and draws paler colors" do
      calls = []
      widgets = lambda do |g|
        calls << :button if g.button("go")
        g.checkbox("on", false) { calls << :checkbox }
        g.slider("speed", 1.0, 0.0..4.0) { calls << :slider }
        g.combo("mode", :a, %i[a b]) { calls << :combo }
      end
      click = lambda do |disabled|
        [40, 62, 90, 110].each do |y|
          draw({ type: :mouse_press, x: 100, y: y }, disabled: disabled, &widgets)
          draw({ type: :mouse_release, x: 100, y: y }, disabled: disabled, &widgets)
        end
      end

      click.(true)
      expect(calls).to be_empty
      expect(ui.wants_mouse?).to be(true)
      pale = ui.draw_list.commands.find { |command| command[1] == "go" }.last
      click.(nil)
      expect(calls).to include(:button, :checkbox, :slider)
      expect(pale).not_to eq(ui.draw_list.commands.find { |command| command[1] == "go" }.last)
    end

    it "ends a drag, closes a list, and takes the focus from a field" do
      value = 1.0
      slider = ->(g) { value = g.slider("speed", value, 0.0..4.0) }
      draw({ type: :mouse_press, x: 20, y: 40 }, disabled: false, &slider)
      before = value
      draw({ type: :mouse_move, x: 120, y: 40 }, &slider)
      expect(value).to eq(before)
      draw({ type: :mouse_release, x: 120, y: 40 }, &slider)

      text = "a"
      field = ->(g) { text = g.input_text("name", text) }
      draw({ type: :mouse_press, x: 20, y: 40 }, disabled: false, &field)
      draw({ type: :mouse_release, x: 20, y: 40 }, { type: :key_press, char: "b" }, disabled: false, &field)
      draw({ type: :key_press, char: "c" }, &field)
      expect([text, ui.wants_keyboard?]).to eq(["ab", false])

      combo = ->(g) { g.combo("mode", :a, %i[a other]) }
      draw({ type: :mouse_press, x: 20, y: 40 }, disabled: false, &combo)
      draw({ type: :mouse_release, x: 20, y: 40 }, disabled: false, &combo)
      draw(disabled: false, &combo)
      expect(ui.draw_list.commands.map { |command| command[1] }).to include("other")
      draw(&combo)
      expect(ui.draw_list.commands.map { |command| command[1] }).not_to include("other")
    end

    it "is skipped by Tab, stays in effect inside of a nested block, and ends with its block" do
      values = { a: "a", b: "b", c: "c" }
      fields = lambda do |g|
        values[:a] = g.input_text("a", values[:a])
        g.disabled { g.disabled(false) { values[:b] = g.input_text("b", values[:b]) } }
        values[:c] = g.input_text("c", values[:c])
      end
      draw({ type: :mouse_press, x: 20, y: 40 }, disabled: false, &fields)
      draw({ type: :mouse_release, x: 20, y: 40 }, { type: :key_press, key: :tab }, { type: :key_press, char: "x" }, disabled: false, &fields)
      draw(disabled: false, &fields)
      expect(values).to eq(a: "a", b: "b", c: "cx")
    end
  end
end
