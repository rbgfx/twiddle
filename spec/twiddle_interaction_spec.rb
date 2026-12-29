# frozen_string_literal: true

RSpec.describe "The mouse and the keyboard in Twiddle" do
  let(:ui) { Twiddle::Context.new }

  def move(x, y) = { type: :mouse_move, x: x, y: y }
  def press(x, y, **more) = { type: :mouse_press, x: x, y: y, **more }
  def release(x, y) = { type: :mouse_release, x: x, y: y }
  def scroll(steps) = { type: :scroll, dx: 0, dy: steps }
  def key(name, *modifiers) = { type: :key_press, key: name, modifiers: modifiers }
  def type(text) = text.chars.map { |character| { type: :key_press, key: character, char: character } }
  def click(x, y) = [press(x, y), release(x, y)]

  def rects(color) = ui.draw_list.commands.select { |command| command[0] == :fill_rect && command[5] == ui.theme[color] }.map { |command| command[1, 4] }
  def texts = ui.draw_list.commands.select { |command| command[0] == :text }.map { |command| command[1] }
  def width_of(text) = ui.send(:text_width, text)

  # Runs the block in one frame for each list of events, and returns its values.
  def frames(*steps, delta_time: 0.1)
    steps.map do |events|
      result = nil
      ui.frame(events: [events].flatten, delta_time: delta_time) { |g| result = yield g }
      result
    end
  end

  describe "a widget" do
    widgets = {
      button: [->(g) { g.button("Go") }, 22], slider: [->(g) { g.slider("Size", 1, 0..9, width: 90) }, nil], range_slider: [->(g) { g.range_slider("Span", 1..2, 0..9, width: 90) }, nil],
      drag: [->(g) { g.drag("Angle", 1, width: 90) }, 18], field: [->(g) { g.input_text("Name", "", width: 90) }, 22], list: [->(g) { g.list_box("Pick", "a", %w[a b], rows: 2, width: 90) }, 44],
      tree: [->(g) { g.tree_node("Node") }, 22], combo: [->(g) { g.combo("Choice", "a", %w[a b], width: 90) }, 22], tab: [->(g) { g.tabs("Tabs", "a", %w[a]) }, 22]
    }

    widgets.each do |name, (widget, height)|
      it "reacts to the mouse from its first to its last pixel (#{name})" do
        # The rail of a slider belongs to it, and two pixels below.
        react = lambda do |x, y|
          frames(move(x, y)) do |g|
            g.indent(20)
            widget.call(g)
            g.tooltip("tip", delay: 0)
          end.first
        end
        react.call(-1, -1)
        height ||= rects(:slider).first[1] + 6
        row = (0..260).select { |x| react.call(x, 5) }
        expect(row).to eq([*20..row.last])
        expect(row.length).to eq(90) if %i[slider range_slider drag field list combo].include?(name)
        column = (-2..60).select { |y| react.call(30, y) }
        expect(column).to eq([*0...height])
      end
    end

    it "shows a tooltip once the mouse has rested on it, and starts again on the next one" do
      draw = lambda do |g|
        g.button("one", width: 50)
        first = g.tooltip("first", delay: 0.25)
        g.button("two", width: 50)
        [first, g.tooltip("second", delay: 0.25)]
      end
      ui.frame(events: [move(5, 5)], delta_time: 0) { |g| draw.call(g) }
      expect(frames([], [], [], [move(5, 35)], [], [], [], [move(5, 5)], [], [move(300, 300)], [move(5, 5)], [], [], delta_time: 0.125, &draw)).to eq(
        [[false, false], [true, false], [true, false], [false, false], [false, false], [false, true], [false, true], [false, false], [false, false], [false, false], [false, false], [false, false], [true, false]]
      )
    end
  end

  describe "a slider" do
    it "goes to where it is pressed, and follows the mouse until the release" do
      value = 0.0
      seen = []
      steps = [press(20, 5), move(65, 200), move(-50, 5), move(500, 5), move(29, 5), release(29, 5), move(80, 5), press(300, 300), move(50, 5)]
      found = frames(*steps) do |g|
        g.indent(20)
        value = g.slider("Size", value, 0.0..2.0, width: 90) { |number| seen << number }
      end
      expect(found.map { |number| number.round(6) }).to eq([0.0, 1.0, 0.0, 2.0, 0.2, 0.2, 0.2, 0.2, 0.2])
      expect(seen.length).to eq(4)
    end

    it "takes a number from the keyboard after a click with Control or Command, only on itself" do
      %i[control command].each do |modifier|
        value = 5
        draw = ->(g) { value = g.slider("Size #{modifier}", value, 0..10, width: 90) }
        frames([press(300, 300, modifiers: [modifier])], [release(300, 300)], &draw)
        expect(ui.wants_keyboard?).to be(false)
        frames([press(45, 5, modifiers: [modifier])], [release(45, 5)], [key(:a, modifier), *type("7")], &draw)
        expect([value, ui.wants_keyboard?]).to eq([7, true])
        frames([key(:enter)], [], &draw)
        expect(ui.wants_keyboard?).to be(false)
      end
      value = 5
      frames([press(63, 5, modifiers: [:shift])]) { |g| value = g.slider("Size", value, 0..10, width: 90) }
      expect(value).to eq(7)
    end

    it "with two handles moves the nearer one, and swaps them when one passes the other" do
      span = 2.0..6.0
      draw = lambda do |g|
        g.indent(20)
        span = g.range_slider("Span", span, 0.0..10.0, width: 100)
        [span.begin, span.end].map { |number| number.round(6) }
      end
      # The middle between the handles is 40.
      expect(frames(press(59, 5), move(70, 5), move(100, 5), move(500, 5), move(-90, 5), release(0, 5), move(50, 5), &draw)).to eq([[3.9, 6.0], [5.0, 6.0], [6.0, 8.0], [6.0, 10.0], [0.0, 6.0], [0.0, 6.0], [0.0, 6.0]])
      span = 2.0..6.0
      expect(frames(press(60, 5), move(80, 5), move(30, 5), &draw)).to eq([[2.0, 4.0], [2.0, 6.0], [1.0, 2.0]])
      expect(rects(:accent).last).to eq([30, rects(:slider).last[1], 10, 4])
      expect(rects(:text).last(2).map(&:first)).to eq([29, 39])
      span = 4.0..4.0
      expect(frames(release(0, 0), press(60, 5), move(60, 5), move(90, 5), &draw).last).to eq([4.0, 7.0])
    end
  end

  it "changes a number by the distance that the mouse is dragged" do
    value = 10.0
    seen = []
    draw = lambda do |g|
      g.indent(20)
      value = g.drag("Angle", value, speed: 0.5, range: 0..20, width: 90) { |number| seen << number }
    end
    expect(frames(press(60, 5), move(70, 5), move(40, 300), move(500, 5), move(-500, 5), move(62, 5), release(62, 5), move(90, 5), press(62, 18), move(80, 18), release(80, 18), &draw)).to eq([10.0, 15.0, 0.0, 20.0, 0.0, 11.0, 11.0, 11.0, 11.0, 11.0, 11.0])
    expect(seen).to eq([15.0, 0.0, 20.0, 0.0, 11.0])
    # The program can change the number too.
    value = 3.0
    frames([], &draw)
    expect(seen.last).to eq(3.0)

    captions = [1.0, 0.0001].map { |speed| frames([]) { |g| g.drag("A", 1.23456, speed: speed) } && texts.last }
    expect(captions).to eq(["A: 1.235", "A: 1.2346"])
  end

  it "reads a number only if it lies in a range that increases" do
    [5..5, 5..1].each { |range| expect { frames([]) { |g| g.input_number("Count", 5, range: range) } }.to raise_error(ArgumentError, "numeric input range must increase") }
    value = 5
    draw = ->(g) { value = g.input_number("Count", value, range: 1..20, step: 5) }
    frames(click(5, 5), [key(:a, :control), *type("12")], &draw)
    expect(value).to eq(10)
  end

  describe "a text field" do
    let(:letter) { width_of("m") }

    # The place of a character in a field at the left edge.
    def at(text, position) = 4 + width_of(text[0, position])

    # Types into the field, and returns the text with the marks of the selection, which takes the place of what is typed.
    def selected(text, *steps, **options)
      ui = Twiddle::Context.new
      value = text
      steps.each do |events|
        events, time = events if events.last.is_a?(Numeric)
        ui.frame(events: events, delta_time: time || 0.1) { |g| g.input_text("Name", text, width: 400, **options) }
      end
      ui.frame(events: type("|")) { |g| value = g.input_text("Name", text, width: 400, **options) }
      value
    end

    it "places the cursor nearest to the click, except in the first one" do
      text = "min wide"
      (0..text.length).each do |position|
        place = at(text, position)
        expect(selected(text, click(2, 5), [click(place, 5), 1])).to eq(text.dup.insert(position, "|"))
        expect(selected(text, click(place, 5))).to eq("#{text}|")
      end
      left, right = at(text, 2), at(text, 3)
      expect(selected(text, click(2, 5), [click(left + 1, 5), 1])).to eq("mi|n wide")
      expect(selected(text, click(2, 5), [click(right - 1, 5), 1])).to eq("min| wide")
      expect(selected(text, click(2, 5), [click((left + right) / 2.0, 5), 1])).to eq("mi|n wide")
    end

    it "selects a word with two clicks, and all of it with three or more" do
      text = "one two  three"
      place = at(text, 5) + 1
      again = ->(count, x = place, y = 5, time = 0.1) { selected(text, click(place, 5), *([[click(x, y), time]] * (count - 1))) }
      expect([1, 2, 3, 4, 5].map { |count| again[count] }).to eq(["#{text}|", "one |  three", "|", "|", "|"])
      # Within four pixels and 0.4 seconds, two clicks belong together.
      expect([[place + 4, 5], [place - 4, 5], [place, 9], [place, 1]].map { |x, y| selected("mmmmmmmmmm", click(place, 5), click(x, y)) }).to all(eq("|"))
      [[place + 5, 5], [place - 5, 5], [place, 10]].each { |x, y| expect(selected("mmmmmmmmmm", click(place, 5), click(x, y))).to match(/m+\|m*/) }
      edit = ui.instance_exec { Twiddle.const_get(:TextEdit) }.new("one two")
      expect([0, 0.4, 0.8, 1.2, 1.7].map { |time| edit.click(1, time, 0, 0) }).to eq([1, 2, 3, 3, 1])
      # On the space between two words, the click belongs to the word that ends there, and on the second one to the space.
      expect([3, 8].map { |position| selected(text, click(at(text, position), 5), click(at(text, position), 5)) }).to eq(["| two  three", "one two |three"])
      expect(selected(text, click(390, 5), click(390, 5))).to eq("one two  |")
      expect(selected("secret words", click(at("************", 2), 5), click(at("************", 2), 5), password: true)).to eq("|")
    end

    it "selects from the press to the mouse, by words after two clicks" do
      text = "one two three"
      drag = ->(from, *to, count: 1) { selected(text, click(2, 5), [[], 1], *([click(at(text, from), 5)] * (count - 1)), [press(at(text, from), 5)], *to.map { |position| [move(at(text, position), 5)] }) }
      expect([drag[2, 6], drag[6, 2], drag[2, 6, 4], drag[2, 6, 2], drag[2, 13], drag[6, 0]]).to eq(["on|o three", "on|o three", "on|two three", "on|e two three", "on|", "|o three"])
      expect([drag[5, 9, count: 2], drag[5, 1, count: 2], drag[5, 5, count: 2], drag[5, 9, 5, count: 2]]).to eq(["one |", "| three", "one | three", "one | three"])
      # The end of a drag does not count as the first of two clicks.
      expect(selected(text, click(2, 5), [[press(at(text, 2), 5)], 1], [move(at(text, 6), 5)], [release(at(text, 2), 5)], click(at(text, 2), 5))).to eq("on|e two three")
    end

    it "deletes, moves, and undoes in steps" do
      text = "one two three"
      after = lambda do |*keys|
        value = text
        ui = Twiddle::Context.new
        [click(2, 5), keys].each { |events| ui.frame(events: events) { |g| value = g.input_text("Name", value) } }
        value
      end
      expect(after[key(:backspace), key(:delete)]).to eq("one two thre")
      expect(after[key(:home), key(:backspace), key(:delete)]).to eq("ne two three")
      expect(after[key(:left), key(:delete), key(:delete)]).to eq("one two thre")
      expect(after[key(:left, :alt), key(:left, :alt), *type("|")]).to eq("one |two three")
      expect(after[*[key(:left, :alt)] * 4, *type("|")]).to eq("|one two three")
      expect(after[key(:home), key(:right, :alt), *type("|"), key(:right, :alt), *type("|")]).to eq("one| two| three")
      expect(after[key(:home), *[key(:right, :alt)] * 4, *type("|")]).to eq("one two three|")
      expect(after[key(:left, :command), *type("|"), key(:right, :command), *type("|")]).to eq("|one two three|")
      expect(after[key(:home), key(:right, :alt, :shift), key(:right, :alt, :shift), key(:backspace)]).to eq(" three")
      # A word is one step, and so are several deletions.
      expect(after[*type(" four five"), key(:z, :control)]).to eq("one two three four ")
      expect(after[*type(" four five"), key(:z, :control), key(:z, :control)]).to eq("one two three ")
      expect(after[key(:backspace), key(:backspace), key(:z, :control)]).to eq(text)
      expect(after[*type(" four"), key(:z, :control), key(:z, :control), key(:y, :control)]).to eq("one two three ")
    end

    it "keeps the cursor in view when the text is wider" do
      text = "m" * 30
      draw = ->(g) { g.input_text("Name", text, width: 60) }
      cursor = -> { ui.draw_list.commands.reverse.find { |command| command[0] == :line }[1] }
      frames(click(5, 5), &draw)
      expect(cursor.call).to eq(4 + 52)
      frames([key(:left)], &draw)
      expect(cursor.call).to eq(4 + 52 - letter)
      frames([key(:home)], &draw)
      expect(cursor.call).to eq(4)
      frames([key(:right)], &draw)
      expect(cursor.call).to eq(4 + letter)
    end

    it "gives the keyboard back when the mouse is pressed elsewhere" do
      draw = ->(g) { g.input_text("Name", "text", width: 60) }
      wants = [click(5, 5), [], [press(5, 24)], []].map { |events| frames(events, &draw) && ui.wants_keyboard? }
      expect(wants).to eq([true, true, false, false])
    end
  end

  describe "a text area" do
    let(:line) { ui.instance_variable_get(:@font).line_height + 4 }

    def area(text, *steps, rows: 3, width: 200)
      ui = Twiddle::Context.new
      steps.each { |events| ui.frame(events: events, delta_time: 0.1) { |g| text = g.text_area("Notes", text, rows: rows, width: width) } }
      text
    end

    it "places the cursor in the line under the mouse" do
      text = "first\nsecond\nthird"
      middle = ->(row) { 4 + row * line + line / 2 }
      expect(area(text, click(4, middle[1]), type("|"))).to eq("first\n|second\nthird")
      expect(area(text, click(4 + width_of("th"), middle[2]), type("|"))).to eq("first\nsecond\nth|ird")
      expect(area(text, click(190, middle[0]), type("|"))).to eq("first|\nsecond\nthird")
      expect(area(text, [press(4, 4 + line - 1), release(4, 4)], type("|"))).to eq("|first\nsecond\nthird")
      expect(area(text, click(4, 4 + line), type("|"))).to eq("first\n|second\nthird")
    end

    it "selects the word or the line under several clicks" do
      text = "one two\nthree four\n\nfive"
      middle = ->(row) { 4 + row * line + line / 2 }
      at = ->(row, position) { click(4 + width_of(text.lines[row][0, position]) + 1, middle[row]) }
      expect(area(text, at[1, 1], at[1, 1], type("|"), rows: 5)).to eq("one two\n| four\n\nfive")
      expect(area(text, at[1, 1], at[1, 1], at[1, 1], type("|"), rows: 5)).to eq("one two\n|\n\nfive")
      expect(area(text, *[at[0, 1]] * 3, type("|"), rows: 5)).to eq("|\nthree four\n\nfive")
      expect(area(text, *[at[3, 1]] * 3, type("|"), rows: 5)).to eq("one two\nthree four\n\n|")
      # An empty line has nothing to select.
      expect(area(text, *[at[2, 0]] * 2, type("|"), rows: 5)).to eq("one two\nthree four\n|\nfive")
    end

    it "moves by lines and scrolls with the wheel" do
      text = (1..9).map { |number| "line #{number}" }.join("\n")
      expect(area(text, click(4, 10), [key(:down), key(:down), key(:end), *type("|")])).to include("line 3|\n")
      expect(area(text, click(4 + width_of("li"), 10), [key(:down), key(:down), *type("|")])).to include("li|ne 3\n")
      expect(area(text, click(4, 10), [key(:down), key(:page_up), key(:up), *type("|")])).to start_with("|line 1")

      frames([], []) { |g| g.text_area("Fresh", text, rows: 3, width: 200) }
      top = -> { rects(:slider).last[1] }
      height = 3 * line + 8
      content = 9 * line + 8
      tops = [[move(5, 5), scroll(-1)], [scroll(-1)], [scroll(-90)], [scroll(1)], [scroll(90)], [move(5, height), scroll(-1)]].map do |events|
        frames(events) { |g| g.text_area("Fresh", text, rows: 3, width: 200) }
        top.call
      end
      expect(tops).to eq([20, 40, content - height, content - height - 20, 0, 0].map { |offset| offset * height / content })
      expect(rects(:slider).last).to eq([196, 0, 4, height * height / content])
    end
  end

  describe "a list" do
    let(:options) { (1..12).map { |number| "option #{number}" } }

    it "scrolls by the wheel only below the mouse, and picks the row under it" do
      value = "option 1"
      draw = lambda do |g|
        g.indent(20)
        value = g.list_box("Pick", value, options, rows: 4, width: 90)
        texts.grep(/option/).first
      end
      frames([], &draw)
      expect(frames([move(30, 5), scroll(-1)], [scroll(-1)], [scroll(-0.4)], [move(30, 88), scroll(-5)], [move(19, 5), scroll(-5)], [move(30, 5), scroll(-90)], [scroll(90)], &draw)).to eq(
        ["option 1", "option 2", "option 3", "option 3", "option 3", "option 9", "option 1"]
      )
      picked = [[30, 0], [30, 21], [30, 22], [109, 87], [30, 88], [110, 5]].map { |x, y| frames([press(x, y), release(x, y)], &draw) && value }
      expect(picked).to eq(["option 1", "option 1", "option 2", "option 4", "option 4", "option 4"])
      frames([press(30, 5)], &draw)
      expect(ui.wants_mouse?).to be(true)
    end

    it "keeps the row of an empty place, and says so to the program" do
      seen = []
      value = "b"
      frames(click(5, 100), click(5, 5), click(5, 5)) { |g| value = g.list_box("Pick", value, %w[a b], rows: 6, width: 90) { |option| seen << option } }
      expect([value, seen]).to eq(["a", ["a"]])
    end

    it "of a button opens, scrolls, picks, and closes" do
      value = "option 1"
      draw = ->(g) { value = g.combo("Choice", value, options, width: 90) }
      rows = -> { texts.grep(/\Aoption \d+\z/) }
      frames([{ type: :resize }], &draw)
      ui.render(Tessel::Image.new(200, 120))
      frames(click(5, 5), &draw)
      frames([], &draw)
      expect(rows.call).to eq(options.first(4))
      tops = [[move(5, 30), scroll(-1)], [scroll(-1)], [move(5, 21), scroll(-1)], [move(5, 110), scroll(-1)], [move(5, 30), scroll(-90)], [scroll(90)]].map { |events| frames(events, &draw) && rows.call.first }
      expect(tops).to eq(["option 1", "option 2", "option 2", "option 2", "option 9", "option 1"])
      frames([press(89, 109)], &draw)
      expect(value).to eq("option 4")
      frames([release(89, 109)], [], &draw)
      expect(rows.call).to eq([])

      # The list opens at the picked row, and a press beside it closes it without a choice.
      { [90, 30] => "option 4", [5, 120] => "option 4", [0, 24] => "option 1" }.each do |(x, y), expected|
        frames(click(5, 5), [], [press(x, y)], [release(x, y)], [], &draw)
        expect([value, rows.call]).to eq([expected, []])
      end
      frames(click(5, 5), [], click(5, 5), [], &draw)
      expect(rows.call).to eq([])
    end

    it "opens at the right mouse button over the last widget, and moves into the image" do
      ui.frame { |g| g.button("Go", width: 60) }
      ui.render(Tessel::Image.new(200, 150))
      picked = nil
      draw = lambda do |g|
        g.button("Go", width: 60)
        picked = g.context_menu(%w[Copy Paste])
      end
      frames([press(70, 5, button: 3, button_name: :right)], [], &draw)
      expect(texts).not_to include("Copy")
      frames([press(50, 10, button: 3, button_name: :right)], [], &draw)
      expect(rects(:input).last).to eq([50, 10, width_of("Paste") + 22, 44])
      frames([release(50, 10)], [press(52, 10 + 22)], &draw)
      expect(picked).to eq("Paste")
      frames([release(52, 34)], [], &draw)
      expect([picked, texts.include?("Copy")]).to eq([nil, false])

      narrow = 200 - width_of("Paste") - 22
      wide = lambda do |g|
        g.button("Go", width: 200)
        g.context_menu(%w[Copy Paste])
      end
      frames([press(190, 5, button: 3, button_name: :right)], [], &wide)
      expect(rects(:input).last.first).to eq(narrow)
      frames([press(150, 5, button: 3, button_name: :right)], [], &wide)
      expect(texts).not_to include("Copy")
    end
  end

  describe "a window" do
    def layout = ui.layout.transform_values { |place| place.values_at("x", "y", "width", "height") }

    it "moves by its title and changes its size by its corner" do
      draw = ->(g) { g.window("One", x: 10, y: 20, width: 200, height: 100) { g.label("text") } }
      frames([], [press(10, 20)], [move(15, 27)], [move(-40, 200)], [release(-40, 200)], [move(0, 0)], &draw)
      expect(layout["One"]).to eq([-40, 200, 200, 100])
      frames([press(159, 221)], [move(160, 224)], [release(161, 225)], &draw)
      expect(layout["One"]).to eq([-40, 200, 200, 100])
      # The last 18 pixels fold the window.
      expect(ui.layout["One"]["collapsed"]).to be(true)
      frames([press(142, 200)], [release(142, 200)], &draw)
      expect(ui.layout["One"]["collapsed"]).to be(false)
      frames([press(141, 221)], [move(151, 31)], [release(151, 31)], &draw)
      expect(layout["One"]).to eq([-30, 10, 200, 100])

      # The corner has ten pixels.
      frames([press(159, 100)], [move(200, 150)], [release(200, 150)], &draw)
      expect(layout["One"]).to eq([-30, 10, 200, 100])
      frames([press(160, 100)], [move(200, 150)], [release(200, 150)], &draw)
      expect(layout["One"]).to eq([-30, 10, 240, 150])
      frames([press(209, 159)], [move(0, 0)], [release(0, 0)], [move(300, 300)], &draw)
      expect(layout["One"]).to eq([-30, 10, 80, 66])
    end

    it "closes by its cross, and folds by the mark beside it" do
      closed = 0
      draw = ->(g) { g.window("One", x: 10, y: 20, width: 200, height: 100, on_close: -> { closed += 1 }) { g.label("text") } }
      states = [192, 209, 191, 174, 173, 210].map do |x|
        frames([press(x, 41)], [release(x, 41)], &draw)
        [closed, ui.layout["One"]["collapsed"]]
      end
      expect(states).to eq([[1, false], [2, false], [2, true], [2, false], [2, false], [2, false]])
      frames([press(200, 42)], [release(200, 42)], [press(200, 19)], [release(200, 19)], &draw)
      expect(closed).to eq(2)
    end

    it "scrolls by the wheel over its body as far as its content goes" do
      draw = lambda do |g|
        g.window("One", x: 10, y: 20, width: 200, height: 100) { 10.times { |index| g.label("row #{index}") } }
        ui.instance_variable_get(:@windows)["One"].values_at(:scroll_y, :content_height)
      end
      frames([], &draw)
      top = -> { ui.draw_list.commands.find { |command| command[0] == :text && command[1] =~ /row/ }&.at(3) }
      full = frames([], &draw).last.last
      offsets = [[move(20, 42), scroll(-1)], [scroll(-1)], [scroll(1)], [move(20, 41), scroll(-1)], [move(20, 120), scroll(-1)], [move(209, 119 - 10), scroll(-1)], [move(20, 50), scroll(-90)], [scroll(90)]].map { |events| frames(events, &draw).last.first }
      expect(offsets).to eq([20, 40, 20, 20, 20, 40, full - 78, 0])
      expect(top.call).to be > 42
    end

    it "comes to the front with a press, and keeps the ones below from the mouse" do
      pressed = []
      draw = lambda do |g|
        g.window("One", x: 0, y: 0, width: 200, height: 100) { pressed << :one if g.button("Go", width: 100) }
        g.window("Two", x: 50, y: 0, width: 200, height: 100) { pressed << :two if g.button("Go", width: 100) }
      end
      frames([], [press(70, 40)], [release(70, 40)], &draw)
      expect([pressed, ui.layout.keys]).to eq([[:two], %w[One Two]])
      frames([press(20, 40)], [release(20, 40)], [press(70, 40)], [release(70, 40)], &draw)
      expect([pressed, ui.layout.keys]).to eq([%i[two one one], %w[Two One]])
      frames([press(249, 99)], [release(249, 99)], &draw)
      expect(ui.layout.keys).to eq(%w[One Two])
      expect([[249, 99], [250, 50], [100, 100], [0, 0]].map { |x, y| frames([move(x, y)], &draw) && ui.wants_mouse? }).to eq([true, false, false, true])
    end

    it "of a saved layout keeps its title in the image" do
      { [500, 90] => [160, 78], [-300, -20] => [-160, 0], [30, 40] => [30, 40], [160, 78] => [160, 78], [-160, 0] => [-160, 0] }.each do |(x, y), place|
        context = Twiddle::Context.new
        context.frame(events: []) { nil }
        context.render(Tessel::Image.new(200, 100))
        context.layout = { "One" => { "x" => x, "y" => y, "width" => 200, "height" => 100 } }
        context.frame(events: []) { |g| g.window("One") { nil } }
        expect(context.layout["One"].values_at("x", "y")).to eq(place)
      end
    end
  end

  it "keeps a tooltip in the image" do
    ui.frame { nil }
    ui.render(Tessel::Image.new(200, 100))
    width = width_of("tip") + 12
    height = nil
    place = lambda do |x, y|
      frames(move(x, y)) do |g|
        g.list_box("", "a", %w[a], rows: 5, width: 200)
        g.tooltip("tip", delay: 0)
      end
      rects(:tooltip).last.tap { |rect| height = rect[3] }.first(2)
    end
    expect(place[5, 5]).to eq([13, 13])
    edge = 200 - width - 8
    bottom = 100 - height - 8
    expect([place[edge, 5], place[edge + 1, 5], place[199, 5]].map(&:first)).to eq([200 - width] * 3)
    expect([place[5, bottom], place[5, bottom + 1], place[5, 99]].map(&:last)).to eq([bottom + 8, bottom + 1 - height - 4, 95 - height])
  end

  it "shows the value of the point or the bar under the mouse" do
    values = [3, 1, 4, 1.5]
    show = lambda do |name, x|
      frames(move(x, 5)) do |g|
        g.indent(20)
        g.public_send(name, "Load", values, width: 90)
      end
    end
    { plot_lines: { 20 => "3", 34 => "3", 36 => "1", 65 => "4", 109 => "1.5" }, plot_bars: { 20 => "3", 42 => "3", 43 => "1", 65 => "4", 109 => "1.5" } }.each do |name, points|
      points.each do |x, text|
        show.call(name, x)
        expect(texts.last).to eq(text), [name, x].inspect
      end
      [19, 110].each do |x|
        show.call(name, x)
        expect(rects(:tooltip)).to eq([]), [name, x].inspect
      end
    end
  end

  it "belongs to whom the press was for until all buttons are up" do
    draw = ->(g) { g.button("Go", width: 60) }
    press_with = ->(x, button) { { type: :mouse_press, x: x, y: 5, button: button } }
    release_with = ->(x, button) { { type: :mouse_release, x: x, y: 5, button: button } }
    owners = [[press_with[100, 1]], [move(5, 5)], [press_with[5, 3]], [release_with[5, 1]], [release_with[5, 3]], [move(5, 5)], [press_with[5, 1]], [move(100, 5)], [release_with[100, 1]], [move(100, 5)]].map { |events| frames(events, &draw) && ui.wants_mouse? }
    expect(owners).to eq([false, false, false, false, false, true, true, true, true, false])
  end

  it "counts in the pixels of the widgets when they are drawn larger" do
    large = Twiddle::Context.new(scale: 2)
    pressed = [[90, 20], [30, 60]].map do |x, y|
      large.frame(events: click(x, y)) { |g| [g.button("one", width: 50), g.button("two", width: 50)] }.then { nil }
      large.frame(events: []) { nil }
      result = nil
      large.frame(events: click(x, y)) { |g| result = [g.button("one", width: 50), g.button("two", width: 50)] }
      result
    end
    expect(pressed).to eq([[true, false], [false, true]])

    image = Tessel::Image.new(400, 200)
    large.frame(events: []) { |g| g.window("Ask", modal: true, width: 100, height: 60) { nil } }
    large.render(image)
    other = Twiddle::Context.new(scale: 2)
    other.frame(events: []) { nil }
    other.render(image)
    other.frame(events: []) { |g| g.window("Ask", modal: true, width: 100, height: 60) { nil } }
    expect(other.layout["Ask"].values_at("x", "y")).to eq([50, 20])
  end

  it "fills a range that does not start at zero between its handles" do
    value = 10.0..20.0
    frames([], press(25, 5)) { |g| value = g.range_slider("Span", value, 10.0..20.0, width: 100) }
    expect(value).to eq(12.5..20.0)
    expect(rects(:accent).first.values_at(0, 2)).to eq([25, 75])
  end

  it "draws lines and bars between the lowest and the highest value" do
    lines = lambda do |*values, **options|
      frames([]) { |g| g.plot_lines("Load", values, width: 100, height: 40, **options) }
      ui.draw_list.commands.select { |command| command[0] == :line }.map { |command| command[1, 4].map(&:round) }
    end
    expect(lines.call(10, 15, 20, minimum: 10, maximum: 20)).to eq([[0, 40, 50, 20], [50, 20, 100, 0]])
    expect(lines.call(-5, 5, minimum: -10, maximum: 10)).to eq([[0, 30, 100, 10]])

    bars = lambda do |count|
      frames([]) { |g| g.plot_bars("Load", [1] * count, width: 90, height: 40) }
      rects(:plot).map { |rectangle| rectangle[2] }.uniq
    end
    expect([3, 30, 45].map(&bars)).to eq([[29], [2], [2]])
    expect(ui.draw_list.commands.find { |command| command[0] == :text && command[1] == "Load" }[2, 2]).to eq([98, ui.send(:text_top)])
  end

  it "opens a part of a tree only if the mouse was pressed on it" do
    found = frames(press(300, 300), release(5, 5), press(5, 5), release(5, 5)) do |g|
      open = false
      g.tree_node("Node") { open = true }
      open
    end
    expect(found).to eq([false, false, false, true])
  end

  it "takes a click for the character under it, wherever the field stands" do
    text = "abcdef"
    draw = lambda do |g|
      g.indent(60)
      text = g.input_text("Name", text, width: 90)
    end
    frames(click(80, 5), [], [], [], [], [], click(64 + width_of("abc"), 5), type("X"), &draw)
    expect(text).to eq("abcXdef")
  end

  it "places a widget beside the last name of a menu" do
    names = %w[File Edit Window Developer Help]
    frames([]) do |g|
      g.indent(30)
      g.menu(names.to_h { |name| [name, %w[a b]] })
      g.same_line
      g.button("Next", width: 50)
    end
    expect(rects(:button).last.first).to eq(30 + names.sum { |name| width_of(name) + 16 } + 10)
  end

  it "draws the part of a picture that is not scrolled out of a window" do
    picture = Tessel::Image.new(40, 100).fill_rect(0, 0, 40, 100, [255, 0, 0, 255])
    image = Tessel::Image.new(200, 200)
    draw = lambda do |g|
      g.window("Pictures", x: 0, y: 0, width: 150, height: 90) { g.image(picture) }
    end
    red = [[], [move(50, 50), scroll(-1)]].map do |events|
      frames(events, [], &draw)
      ui.render(image)
      (0...200).select { |y| image[20, y].first(3) == [255, 0, 0] }
    end
    expect(red.first.first).to eq(30)
    expect(red.last).to eq([*22..red.first.last])
  end

  it "marks a folded window with a cross and an open one with a line" do
    marks = [[], click(231, 10)].map do |events|
      frames(events, []) { |g| g.window("One", x: 0, y: 0, width: 240, height: 90) { nil } }
      rects(:text).map { |x, y, width, height| [x, y - ui.send(:icon_top), width, height] }
    end
    expect(marks.first).to include([226, 10, 7, 1])
    expect(marks.first).not_to include([229, 7, 1, 7])
    expect(marks.last).to include([226, 10, 7, 1], [229, 7, 1, 7])
  end
end
