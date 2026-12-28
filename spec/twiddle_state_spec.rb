# frozen_string_literal: true

RSpec.describe "The state of Twiddle between widgets and frames" do
  let(:ui) { Twiddle::Context.new }

  def move(x, y) = { type: :mouse_move, x: x, y: y }
  def press(x, y, **more) = { type: :mouse_press, x: x, y: y, **more }
  def release(x, y) = { type: :mouse_release, x: x, y: y }
  def key(name, *modifiers) = { type: :key_press, key: name, modifiers: modifiers }
  def type(text) = text.chars.map { |character| { type: :key_press, key: character, char: character } }

  def commands(name) = ui.draw_list.commands.select { |command| command[0] == name }
  def texts = commands(:text).map { |command| command[1] }
  def place(text) = commands(:text).find { |command| command[1] == text }&.slice(2, 2)
  def rects(color) = commands(:fill_rect).select { |command| command[5] == ui.theme[color] }.map { |command| command[1, 4] }

  # Runs the block in one frame for each list of events, and returns its last value.
  def frames(*steps)
    steps.map do |events|
      result = nil
      ui.frame(events: events) { |g| result = yield g }
      result
    end.last
  end

  describe "a window" do
    it "gives back the place, the indentation, and the columns around it" do
      ui.frame do |g|
        g.indent(20)
        g.button("first")
        g.window("Inner", x: 200, y: 100) do
          g.same_line
          g.label("inside")
        end
        g.same_line
        g.label("beside")
        g.label("below")
        g.columns([60, 80]) do
          g.window("Second", x: 200, y: 400, width: 300) { g.button("wide") }
          g.label("left")
          g.next_column
          g.label("right")
        end
      end
      expect(%w[inside beside below left right].to_h { |text| [text, place(text)] }).to eq(
        "inside" => [208 + 110, 130], "beside" => [20 + 110, 0], "below" => [20, 24], "left" => [20, 48], "right" => [20 + 68, 48]
      )
    end

    it "gives the mouse back to the widgets around it" do
      draw = lambda do |g|
        g.window("Inner", x: 100, y: 100, width: 100, height: 60) { g.button("tall", height: 200) }
        # The window covers the space until 160, and the clip of its content ends there.
        [g.button("loose", width: 90), g.button("tall", height: 300, width: 90)]
      end
      expect(frames([press(50, 10)], [release(50, 10)], &draw)).to eq([true, false])
      expect(frames([press(50, 280)], [release(50, 280)], &draw)).to eq([false, true])
      expect(ui.wants_mouse_at?(50, 280)).to be(true)

      inside = ->(g) { g.window("Inner", x: 100, y: 100, width: 100, height: 60) { g.button("tall", height: 200) } }
      expect(frames([press(120, 150)], [release(120, 150)], &inside)).to be(true)
      expect(frames([press(120, 170)], [release(120, 170)], &inside)).to be(false)
      # The widgets of the frame before do not count any more.
      expect(ui.wants_mouse_at?(50, 280)).to be(false)
    end

    it "keeps everything usable after an error in its close button" do
      error = Class.new(StandardError)
      closing = -> { raise error, "cannot close" }
      draw = ->(g) { g.window("Window", x: 100, y: 100, width: 100, on_close: closing) { g.label("content") } }
      expect { frames([press(190, 110)], &draw) }.to raise_error(error, "cannot close")
      expect(frames([release(190, 110)], [press(10, 10)], [release(10, 10)]) { |g| g.button("loose") }).to be(true)
      expect(texts).to eq(["loose"])
      expect(frames([press(130, 110)], [move(140, 120)], &draw)).to be_nil
      expect(ui.layout["Window"]).to include("x" => 110, "y" => 110)
    end

    it "shows its content again when it gets shorter after scrolling" do
      count = 50
      draw = ->(g) { g.window("Window", x: 0, y: 0, height: 100) { count.times { |index| g.label("line #{index}") } } }
      frames([], [move(20, 50), { type: :scroll, dy: -100 }], &draw)
      expect(place("line 49")).to eq([8, 100 - 24])
      count = 2
      frames([], [], &draw)
      expect(place("line 0")).to eq([8, 30])
    end

    it "keeps its grip active while it is dragged, also away from the pointer" do
      clicks = 0
      draw = ->(g) { g.window("Window", x: 0, y: 0, width: 200, height: 100) { clicks += 1 if g.button("below", width: 192, height: 70) } }
      marks = -> { commands(:fill_rect).last(3).map { |command| command[5] }.uniq }
      frames([], &draw)
      expect(marks.call).to eq([ui.theme[:slider]])
      frames([press(195, 95)], [move(10, 10)], &draw)
      expect([ui.layout["Window"].values_at("width", "height"), marks.call]).to eq([[80, 66], [ui.theme[:text]]])
      frames([release(10, 10)], [press(20, 10)], [move(30, 10)], &draw)
      expect(marks.call).to eq([ui.theme[:slider]])
      expect(clicks).to eq(0)
    end

    it "ends the title before its buttons" do
      title = "M" * 60
      # A button is 18 pixels wide. The sign of the first one starts four pixels behind the text.
      { {} => 200 - 18 - 4, { on_close: -> {} } => 200 - 36 - 4, { modal: true, on_close: -> {} } => 200 - 18 - 8 }.each_with_index do |(options, right), index|
        ui.frame { |g| g.window(title, x: 0, y: index * 100, width: 200, height: 80, **options) { nil } }
        clip = commands(:push_clip).find { |command| command[2] < index * 100 + 22 }
        expect(clip[1] + clip[3]).to eq(right)
      end
    end

    it "clips everything to its body, also behind clipped widgets" do
      image = Tessel::Image.new(20, 60, fill: "#ff0000")
      canvas = nil
      draw = lambda do |g|
        g.window("Window", x: 0, y: 0, width: 100, height: 100) do
          g.list_box("##list", nil, ["M" * 40], rows: 1, width: 40)
          g.label("M" * 40)
          g.image(image)
          g.indent(500) { g.button("outside") }
        end
      end
      [[], [move(20, 50), { type: :scroll, dy: -2 }]].each do |events|
        ui.frame(events: events, &draw)
        canvas = ui.render(Tessel::Image.new(140, 120))
      end
      red = [255, 0, 0, 255]
      # The image starts at 30 + 26 + 24 - 40, and the lowest row of the window belongs to it.
      expect([39, 40, 99, 100].map { |y| canvas[10, y] == red }).to eq([false, true, true, false])
      expect((100...140).to_a.product((0...120).to_a).map { |x, y| canvas[x, y][3] }.uniq).to eq([0])
      ui.frame(events: [{ type: :scroll, dy: 2 }], &draw)
      canvas = ui.render(Tessel::Image.new(140, 120))
      text = ui.theme[:text]
      expect((48...100).any? { |x| (30...52).any? { |y| canvas[x, y] == text } }).to be(false)
      expect((48...100).any? { |x| (56...76).any? { |y| canvas[x, y] == text } }).to be(true)
    end

    it "draws the same in twice the size on a screen of twice the density" do
      draw = lambda do |g|
        g.window("Window", x: 5, y: 5, width: 80, height: 70) { g.checkbox("I", true) }
        g.window("Dialog", width: 60, height: 40, modal: true) { g.label("text") }
      end
      images = [1, 2].map do |scale|
        context = Twiddle::Context.new(scale: scale, theme: { shade: "#00000000" })
        canvas = nil
        2.times do
          context.frame(&draw)
          canvas = context.render(Tessel::Image.new(121 * scale, 81 * scale, fill: "#ff0000"))
        end
        canvas
      end
      expect(images[0][1, 1]).to eq([255, 0, 0, 255])
      expect(images[1].bytes).to eq(images[0].scale_nearest(242, 162).bytes)
    end
  end

  describe "a dialog" do
    it "keeps all others from reacting, and stays in front of them" do
      clicks = []
      draw = lambda do |g|
        g.window("Dialog", x: 100, y: 100, width: 100, height: 80, modal: true) { clicks << :dialog if g.button("dialog", width: 80) }
        clicks << :loose if g.button("loose")
        g.window("Back", x: 150, y: 90, width: 100, height: 80) { clicks << :back if g.button("back", width: 80) }
      end
      frames([], [press(10, 10)], [release(10, 10)], &draw)
      frames([press(220, 100)], [move(230, 110)], [release(230, 110)], &draw)
      frames([press(220, 130)], [release(220, 130)], &draw)
      expect([clicks, ui.layout["Back"].values_at("x", "y")]).to eq([[], [150, 90]])
      frames([press(170, 140)], [release(170, 140)], &draw)
      expect(clicks).to eq([:dialog])
      expect(ui.layout.keys).to eq(%w[Back Dialog])
      expect(rects(:title).map(&:first)).to eq([150, 100])
    end
  end

  it "keeps dialogs and lists that are larger than the image at its top left" do
    ui.render(Tessel::Image.new(100, 60))
    draw = lambda do |g|
      g.menu("I" => ["M" * 30])
      g.window("Dialog", width: 150, height: 90, modal: true) { nil } if ui.layout.any?
    end
    frames([press(5, 5)], [release(5, 5)], &draw)
    expect(rects(:input).map(&:first)).to eq([0])
    ui.layout = { "Other" => { "x" => 0, "y" => 0, "width" => 80, "height" => 66 } }
    frames([], &draw)
    expect(ui.layout["Dialog"].values_at("x", "y")).to eq([0, 0])
  end

  describe "an open list" do
    it "covers the windows below it and moves with its button" do
      above = 0
      value = "a"
      draw = lambda do |g|
        g.window("Behind", x: 0, y: 80, width: 200, height: 100) { nil }
        g.window("Front", x: 0, y: 0, width: 200, height: 60) do
          g.spacing(above)
          value = g.combo("##combo", value, %w[a b c d], width: 100)
        end
      end
      # Four rows below the button, which starts at 30, so the title of the other window lies below the second one.
      frames([], [press(20, 40)], [release(20, 40)], &draw)
      frames([press(20, 85)], &draw)
      expect(rects(:accent)).to eq([[8, 74, 3, 22]])
      frames([move(60, 95)], [release(60, 95)], [], &draw)
      expect([value, ui.layout["Behind"].values_at("x", "y")]).to eq(["b", [0, 80]])

      frames([press(20, 40)], [release(20, 40)], &draw)
      above = 10
      frames([], [press(20, 85)], &draw)
      expect(value).to eq("b")
    end

    it "opens downward if all options fit there" do
      draw = lambda do |g|
        g.spacing(110)
        g.combo("##combo", 1, [1, 2, 3])
      end
      { 198 => 132, 197 => 44 }.each do |height, top|
        ui.render(Tessel::Image.new(200, height))
        frames([], [press(20, 120)], [release(20, 120)], [], &draw)
        expect(rects(:input).map { |rect| rect[1] }).to eq([top])
        frames([press(180, 5)], [release(180, 5)], &draw)
      end
    end

    it "is cut off at its width, but not what lies over it" do
      ui.frame { |g| g.combo("##combo", nil, ["M" * 30], width: 60) }
      draw = lambda do |g|
        g.combo("##combo", nil, ["M" * 30], width: 60)
        g.button("##button", width: 200, height: 100)
        g.tooltip("M" * 10, delay: 0)
      end
      frames([press(5, 5)], [release(5, 5)], [move(100, 60)], &draw)
      canvas = ui.render(Tessel::Image.new(240, 140))
      text = ui.theme[:text]
      expect((60...200).any? { |x| (22...44).any? { |y| canvas[x, y] == text } }).to be(false)
      expect((114...174).any? { |x| (68...88).any? { |y| canvas[x, y] == text } }).to be(true)
    end

    it "of a menu closes when the pointer reaches the next name" do
      draw = lambda do |g|
        g.indent(30)
        picked = g.menu("File" => %w[Open], "Edit" => %w[Undo])
        [picked, g.tooltip("hint", delay: 0)]
      end
      # The names have 24 + 16 pixels.
      expect(frames([move(20, 10)], &draw)).to eq([nil, false])
      expect(frames([move(80, 10)], &draw)).to eq([nil, true])
      expect(frames([move(40, 10)], &draw)).to eq([nil, true])
      frames([press(40, 10)], [release(40, 10)], &draw)
      expect(texts).to include("Open")
      frames([move(80, 10)], &draw)
      expect(texts & %w[Open Undo]).to eq([])
      frames([], &draw)
      expect(texts & %w[Open Undo]).to eq(%w[Undo])
      expect(frames([press(80, 30)], &draw).first).to eq("Undo")
    end
  end

  it "does not click a button, drag a slider, or move a window after the image loses the focus" do
    value = 0
    draw = lambda do |g|
      g.window("Window", x: 0, y: 100) { nil }
      value = g.slider("##slider", value, 0..160)
      g.button("button")
    end
    expect(frames([press(20, 30)], [{ type: :blur }], &draw)).to be(false)
    expect([ui.input.mouse_down, ui.input.mouse_released]).to eq([false, true])
    frames([press(40, 15)], [{ type: :blur }], [move(80, 15)], &draw)
    expect(value).to eq(40)
    frames([press(20, 110)], [{ type: :blur }], [move(50, 150)], &draw)
    expect(ui.layout["Window"].values_at("x", "y")).to eq([0, 100])
  end

  it "forgets the place and the pointer at the start of a frame" do
    frames([move(5, 5)]) { |g| g.button("first") }
    shown = frames([]) do |g|
      g.same_line
      g.label("text")
      g.tooltip("hint", delay: 0)
    end
    expect([place("text")[1], shown]).to eq([0, false])
  end

  it "rejects times that are not numbers" do
    expect { ui.frame(delta_time: nil) { nil } }.to raise_error(TypeError)
    expect { ui.frame { |g| g.tooltip("hint", delay: nil) } }.to raise_error(TypeError)
  end

  it "keeps the widgets of a disabled block disabled after an inner block" do
    clicked = frames([press(10, 10)], [release(10, 10)]) do |g|
      g.disabled do
        g.disabled(false) { g.spacing(0) }
        g.button("button")
      end
    end
    expect(clicked).to be(false)
    expect(frames([press(10, 10)], [release(10, 10)]) { |g| g.button("button") }).to be(true)
  end

  it "finds two widgets with the same label" do
    widgets = {
      button: ->(g) { g.button("I") }, tree: ->(g) { g.tree_node("I") }, list: ->(g) { g.list_box("I", 1, [1]) },
      slider: ->(g) { g.slider("I", 1, 0..2) }, range: ->(g) { g.range_slider("I", 1..2, 0..3) }, drag: ->(g) { g.drag("I", 1) },
      field: ->(g) { g.input_text("I", "") }, area: ->(g) { g.text_area("I", "") }
    }
    found = widgets.select do |_, widget|
      Twiddle::Context.new(debug: true).frame { |g| 2.times { widget.call(g) } }
      false
    rescue Twiddle::Error => error
      error.message.include?("duplicate widget id")
    end
    expect(found.keys).to eq(widgets.keys)
    expect { ui.pop_id }.to raise_error(Twiddle::Error, "ID stack is empty")
    expect { ui.frame { |g| g.window("Window") { 2.times { g.pop_id } } } }.to raise_error(Twiddle::Error, "ID stack is empty")
  end

  describe "sliders" do
    it "count from the start of their range" do
      value = 10.0
      both = 12.0..18.0
      draw = lambda do |g|
        g.indent(30)
        value = g.slider("##one", value, 10..20)
        both = g.range_slider("##both", both, 10..20)
      end
      frames([press(70, 15)], [release(70, 15)], &draw)
      expect(value).to eq(12.5)
      expect(rects(:accent)).to eq([[30, 12, 40, 4], [30 + 32, 24 + 12, 128 - 32, 4]])

      # The left handle passes the right one, which then takes the other half of the drag.
      frames([press(62, 40)], [move(30 + 80, 40)], &draw)
      expect(both).to eq(15.0..18.0)
      frames([move(30 + 144, 40)], &draw)
      expect(both).to eq(18.0..19.0)
      frames([move(300, 40)], &draw)
      expect(both).to eq(18.0..20.0)
      frames([move(30 + 16, 40)], [release(46, 40)], &draw)
      expect(both).to eq(11.0..18.0)
      expect(rects(:accent).last).to eq([30 + 16, 36, 112, 4])
      # A press takes the handle that is nearer.
      frames([press(30 + 74, 40)], [release(104, 40)], &draw)
      expect(both).to eq(11.0..14.625)
      frames([press(30 + 44, 40)], [release(74, 40)], &draw)
      expect(both).to eq(12.75..14.625)
    end

    it "show the digits that a small range far from zero needs" do
      ui.frame do |g|
        g.slider("one", 100.0014249, 100..100.005)
        g.range_slider("two", 100.0014249..100.0016, 100..100.005)
      end
      expect(texts).to eq(["one: 100.00142", "two: 100.00142 - 100.0016"])
    end

    it "change a color up to its full brightness" do
      color = [0, 0, 0]
      frames([press(20, 14)], [move(500, 14)]) { |g| color = g.color_edit("##color", color) }
      expect(color).to eq([255, 0, 0])
    end

    it "reject a range without a length, and steps that are not positive" do
      ui.frame do |g|
        expect { g.slider("I", 5, 5..5) }.to raise_error(ArgumentError, /must increase/)
        expect { g.range_slider("I", 5..5, 5..5) }.to raise_error(ArgumentError, /must increase/)
        expect { g.input_number("I", 5, range: 0..9, step: 0) }.to raise_error(ArgumentError, /step must be positive/)
      end
    end
  end

  it "takes only numbers in the range from a number field" do
    changes = []
    value = 5
    draw = ->(g) { value = g.input_number("##number", value, range: 0..10) { |number| changes << number } }
    frames([press(10, 10)], [release(10, 10)], [key(:backspace)], &draw)
    expect([value, changes]).to eq([5, []])
    frames(type("42"), &draw)
    expect([value, changes.uniq]).to eq([10, [10]])
    frames([key(:a, :control)], type("-3"), &draw)
    expect(value).to eq(0)
  end

  describe "text fields" do
    it "take back only what was typed since the program changed the text" do
      value = "one"
      draw = ->(g) { value = g.input_text("##field", value) }
      frames([press(10, 10)], [release(10, 10)], type("1"), [press(300, 300)], [release(300, 300)], &draw)
      value = "two"
      frames([], [press(10, 10)], [release(10, 10)], [key(:z, :control)], &draw)
      expect(value).to eq("two")
      frames(type("2"), [key(:z, :control)], &draw)
      expect(value).to eq("two")
      frames([key(:z, :control, :shift)], &draw)
      expect(value).to eq("two2")
      frames([key(:z, :control)], type("3"), [key(:z, :control, :shift)], &draw)
      expect(value).to eq("two3")
      # Deleting nothing is no step.
      frames([key(:end)], [key(:delete, :control)], [key(:z, :control)], &draw)
      expect(value).to eq("two")
    end

    it "leave out control characters and the signs of macOS for keys" do
      value = ""
      typed = ["\u001f", " ", "~", "\u007f", "\u009f", "\u00a0", "\u{f6ff}", "\u{f700}", "\u{f8ff}", "\u{f900}"]
      events = typed.map { |character| { type: :key_press, key: :unknown, char: character } }
      frames([press(10, 10)], [release(10, 10)], events) { |g| value = g.input_text("##field", value) }
      expect(value).to eq(" ~\u00a0\u{f6ff}\u{f900}")
    end

    it "take back a hundred steps" do
      value = ""
      clipboard = Struct.new(:clipboard_text).new("x")
      context = Twiddle::Context.new(clipboard: clipboard)
      step = ->(events) { context.frame(events: events) { |g| value = g.input_text("##field", value) } }
      step.call([press(10, 10)])
      step.call([release(10, 10), *[key(:v, :control)] * 101])
      expect(value.length).to eq(101)
      step.call([key(:z, :control)] * 102)
      expect(value).to eq("x")
    end

    it "show their start and no selection without the focus" do
      value = "M" * 20
      draw = ->(g) { value = g.input_text("##field", value, width: 68) }
      frames([press(10, 10)], [release(10, 10)], [key(:a, :control)], &draw)
      expect(place(value)[0]).to eq(4 - (120 - 60))
      expect(rects(:button_hover).length).to eq(1)
      # Clicks also find the text that is scrolled.
      frames([press(4 + 12, 10)], [release(16, 10)], type("x"), &draw)
      expect(value).to eq("#{"M" * 12}x#{"M" * 8}")
      frames([key(:a, :control)], [press(300, 300)], [], &draw)
      expect(place(value)[0]).to eq(4)
      expect(rects(:button_hover)).to eq([])
    end

    it "ignore the keys that change the line" do
      value = "abc"
      draw = ->(g) { value = g.input_text("##field", value) }
      frames([press(10, 10)], [release(10, 10)], [key(:left), key(:up), key(:page_up), key(:down)], type("x"), &draw)
      expect(value).to eq("abxc")
    end

    it "pass the focus on in both directions, past fields that are gone" do
      values = { a: "", b: "", c: "" }
      draw = ->(g) { values.each_key { |name| values[name] = g.input_text("###{name}", values[name]) } }
      frames([press(10, 10)], [release(10, 10)], [key(:tab)], type("1"), [key(:tab, :shift)], type("2"), [key(:tab, :shift)], type("3"), &draw)
      expect(values).to eq(a: "2", b: "1", c: "3")
      frames([key(:tab)], &draw)
      values.delete(:b)
      frames([key(:tab)], type("4"), &draw)
      expect(values).to eq(a: "2", c: "34")
    end
  end

  describe "a text area" do
    # A line has 13 pixels.
    it "moves the cursor by pages and keeps its column" do
      value = (0..9).map { |index| "line #{index}" }.join("\n")
      draw = ->(g) { value = g.text_area("##area", value, rows: 4) }
      cursor = -> { commands(:line).last[1, 2] }
      frames([], [press(4 + 18, 10)], [release(22, 10)], [key(:page_down)], [key(:page_down)], &draw)
      # The last visible line is the ninth, whose cursor starts 4 pixels below the top of the line.
      expect(cursor.call).to eq([4 + 18, 60 - 4 - 13 + 0])
      frames([key(:page_down)], type("x"), &draw)
      expect(value).to end_with("\nlinxe 9")
      frames([key(:down)], type("y"), &draw)
      expect(value).to end_with("\nlinxe 9y")
      frames([key(:up)] * 8 + [key(:home), key(:right), key(:page_up)], type("z"), &draw)
      expect(value).to start_with("lzine 0\n")
    end

    it "finds the line under the pointer after scrolling" do
      value = (0..9).map { |index| "line #{index}" }.join("\n")
      draw = ->(g) { value = g.text_area("##area", value, rows: 4) }
      # Two steps of the wheel are 40 pixels, so the fourth line starts one pixel above the area.
      frames([], [move(20, 20), { type: :scroll, dy: -2 }], [press(4, 10)], [release(4, 10)], type("x"), &draw)
      expect(value.lines[3]).to eq("xline 3\n")
    end

    it "marks the selected part of each line" do
      value = "ab\n\nMMMM"
      frames([], [press(10, 10)], [release(10, 10)], [key(:a, :control)]) { |g| value = g.text_area("##area", value) }
      expect(rects(:button_hover)).to eq([[4, 3, 12 + 4, 13], [4, 16, 4, 13], [4, 29, 24, 13]])
      expect(commands(:line).last[1, 4]).to eq([28, 30, 28, 42])
      frames([key(:home)], [key(:right)], [key(:right, :shift)]) { |g| value = g.text_area("##area", value) }
      expect(rects(:button_hover)).to eq([[10, 29, 6, 13]])
    end

    it "breaks Japanese text where the text of a box breaks" do
      ["これは、とても長い日本語の文です。「括弧」もあります。", "日本語とEnglishの混ざった文、です。", "ー、。ッャ、。々「「「あ」」」い、う"].each do |text|
        (30..120).step(15) do |width|
          ui.frame { |g| g.text_area("##area#{width}#{text}", text, width: width + 12, rows: 40) }
          expect(texts.map(&:rstrip)).to eq(Glyphic::Layout.lines(text, Glyphic.default, width: width, wrap: :break_word).map(&:rstrip))
        end
      end
    end
  end

  it "wraps a label at the edge of its window and a tooltip in the image" do
    words = (["word"] * 40).join(" ")
    ui.render(Tessel::Image.new(150, 150))
    frames([move(100, 60)]) do |g|
      g.window("Window", x: 0, y: 0, width: 150, height: 150) do
        g.indent(40)
        g.button("button", height: 40)
        g.label(words, wrap: true)
      end
      g.button("##behind", width: 150, height: 150)
      g.tooltip(words, delay: 0)
    end
    label, tooltip = texts.grep(/word/).map { |text| text.lines(chomp: true).map(&:length).max }
    # 94 and 138 pixels are left, and a word with its space has 30.
    expect(label).to eq(14)
    expect(tooltip).to eq(19)

    { 150 => 23, 149 => 22, 500 => 50 }.each do |width, count|
      ui.render(Tessel::Image.new(width, 150))
      frames([move(5, 5)]) do |g|
        g.button("##button")
        g.tooltip("M" * 60, delay: 0)
      end
      expect(texts.last.lines.first.chomp.length).to eq(count)
    end
  end

  it "puts what comes after columns below them, wherever they start" do
    ui.frame do |g|
      g.window("Window", x: 50, y: 0, width: 300) do
        g.button("above")
        g.columns(2) do
          g.same_line
          g.label("one")
          g.next_column
          g.same_line(200)
          g.label("two")
        end
        g.same_line
        g.label("beside")
      end
    end
    # The window has 284 pixels for two columns, which start at the same height.
    expect([place("one")[1], place("two")]).to eq([54, [200, 54]])
    expect(place("beside")).to eq([58 + 284 + 10, 54])
  end

  it "keeps the color beside the sliders in the window" do
    ui.frame { |g| g.window("Window", x: 50, y: 0, width: 120) { g.color_edit("##color", [1, 2, 3]) } }
    x, _, width, = commands(:fill_rect).find { |command| command[5] == [1, 2, 3, 255] }[1, 4]
    expect(x + width).to eq(50 + 120 - 8)
  end

  it "stretches images in one direction, and draws at least one pixel" do
    image = Tessel::Image.new(4, 2, fill: "#ff0000")
    line = Tessel::Image.new(100, 1, fill: "#00ff00")
    ui.frame do |g|
      g.image(image, width: 4, height: 6)
      g.image(line, width: 10)
      g.image(Tessel::Image.new(0, 5))
      g.label("below")
    end
    canvas = ui.render(Tessel::Image.new(40, 60))
    expect([[3, 5], [3, 6], [9, 14], [9, 15]].map { |x, y| canvas[x, y] }).to eq([[255, 0, 0, 255], [0, 0, 0, 0], [0, 255, 0, 255], [0, 0, 0, 0]])
    expect(place("below")).to eq([0, 14 + 9])
  end

  it "takes the names of theme colors as strings, and only a Hash" do
    expect(ui.theme("text" => "#010203").theme[:text]).to eq([1, 2, 3, 255])
    expect { Twiddle::Context.new(theme: 5) }.to raise_error(TypeError, /Hash/)
  end
end
