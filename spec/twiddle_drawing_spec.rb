# frozen_string_literal: true

RSpec.describe "Drawing with Twiddle" do
  # One sign for each color, so that the examples can show what they expect as pictures.
  signs = {
    window: ".", title: ":", text: "#", button: "-", button_hover: "=", slider: "_", accent: "@", input: ",",
    progress: "+", progress_background: "~", separator: "|", tooltip: "%", plot: "*", shade: "?"
  }.freeze
  theme = signs.keys.each_with_index.to_h { |name, index| [name, [index * index, 250 - index * 9, 40 + index * 5, 255]] }

  let(:ui) { Twiddle::Context.new(theme: theme) }

  # Draws one frame for each list of events, and returns a part of the last one.
  def picture(x, y, width, height, *steps, &block)
    canvas = nil
    steps = [[]] if steps.empty?
    steps.each do |events|
      ui.frame(events: events, &block)
      canvas = ui.render(Tessel::Image.new(320, 200, fill: ui.theme[:window]))
    end
    known = signs.to_h { |name, sign| [ui.theme[name].pack("C4").unpack1("N"), sign] }
    canvas.crop(x, y, width, height).bytes.unpack("N*").map { |color| known.fetch(color, "!") }.join.scan(/.{#{width}}/)
  end

  define_method(:signs) { signs }

  def move(x, y) = { type: :mouse_move, x: x, y: y }
  def press(x, y, **more) = { type: :mouse_press, x: x, y: y, **more }
  def release(x, y) = { type: :mouse_release, x: x, y: y }

  it "draws a box with a square in it for a checked checkbox" do
    checked = <<~PICTURE.lines(chomp: true)
      --------------------------------
      --------------------------------
      --------------------------------
      --------------------------------
      --------------------------------
      ------############--------------
      ------#----------#--------------
      ------#----------#------#####---
      ------#--@@@@@@--#--------#-----
      ------#--@@@@@@--#--------#-----
      ------#--@@@@@@--#--------#-----
      ------#--@@@@@@--#--------#-----
      ------#--@@@@@@--#--------#-----
      ------#--@@@@@@--#------#####---
      ------#----------#--------------
      ------#----------#--------------
      ------############--------------
      --------------------------------
      --------------------------------
      --------------------------------
      --------------------------------
      --------------------------------
      ................................
    PICTURE
    expect(picture(0, 0, 32, 23) { |g| g.checkbox("I", true) }).to eq(checked)
    expect(picture(0, 0, 32, 23) { |g| g.checkbox("I", false) }).to eq(checked.map { |row| row.tr("@", "-") })
  end

  it "draws a diamond with a square in it for the selected radio button" do
    selected = <<~PICTURE.lines(chomp: true)
      --------------------------------
      ------------#-------------------
      -----------#-#------------------
      ----------#---#---------#####---
      ---------#-----#----------#-----
      --------#-@@@@@-#---------#-----
      -------#--@@@@@--#--------#-----
      ------#---@@@@@---#-------#-----
      -------#--@@@@@--#--------#-----
      --------#-@@@@@-#-------#####---
      ---------#-----#----------------
      ----------#---#-----------------
      -----------#-#------------------
      ------------#-------------------
      --------------------------------
    PICTURE
    expect(picture(0, 4, 32, 15) { |g| g.radio("I", :b, :b) }).to eq(selected)
    expect(picture(0, 4, 32, 15) { |g| g.radio("I", :a, :b) }).to eq(selected.map { |row| row.tr("@", "-") })
  end

  it "points the arrow of a header and a tree node down while they are open" do
    open = <<~PICTURE.lines(chomp: true)
      ------------------------#####---
      --------------------------#-----
      --------#######-----------#-----
      ---------#####------------#-----
      ----------###-------------#-----
      -----------#--------------#-----
      ------------------------#####---
    PICTURE
    closed = <<~PICTURE.lines(chomp: true)
      ---------#--------------#####---
      ---------##---------------#-----
      ---------###--------------#-----
      ---------####-------------#-----
      ---------###--------------#-----
      ---------##---------------#-----
      ---------#--------------#####---
    PICTURE
    { collapsing_header: "-", tree_node: "." }.each do |widget, background|
      rows = [true, false].map { |state| picture(0, 7, 32, 7) { |g| g.public_send(widget, "I###{state}", open: state) { nil } } }
      expect(rows).to eq([open, closed].map { |picture| picture.map { |row| row.tr("-", background) } })
    end
    # A node without rows below it has no arrow.
    expect(picture(0, 7, 32, 7) { |g| g.tree_node("I") }).to eq(closed.map { |row| ("-" * 24 + row[24..]).tr("-", ".") })
  end

  it "marks the selected and the hovered row of a tree" do
    draw = ->(g) { g.tree_node("##one", selected: true); g.tree_node("##two") }
    rows = picture(0, 0, 161, 45, [move(20, 30)], &draw)
    expect(rows).to eq([*["@@@".ljust(161, ".")] * 22, *["=" * 160 + "."] * 22, "." * 161])
    expect(picture(0, 0, 161, 45, [move(20, 5)], &draw)).to eq([*["@@@".ljust(160, "=") + "."] * 22, *["." * 161] * 23])
  end

  it "draws the title of a window with its buttons, and the lines of the corner that resizes it" do
    window = lambda do |**options|
      ->(g) { g.window("I", x: 0, y: 0, width: 60, height: 44, **options) { nil } }
    end
    body = <<~PICTURE.lines(chomp: true)
      ............................................................
      .........................................................##.
      ............................................................
      ............................................................
      ......................................................#####.
      ............................................................
      ............................................................
      ...................................................########.
      ............................................................
    PICTURE
    title = <<~PICTURE.lines(chomp: true)
      ::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
      ::::::::#####:::::::::::::::::::::::::::::::::#:::::#:::::::
      ::::::::::#::::::::::::::::::::::::::::::::::::#:::#::::::::
      ::::::::::#:::::::::::::::::::::::::::::::::::::#:#:::::::::
      ::::::::::#:::::::::::::::::#######::::::::::::::#::::::::::
      ::::::::::#:::::::::::::::::::::::::::::::::::::#:#:::::::::
      ::::::::::#::::::::::::::::::::::::::::::::::::#:::#::::::::
      ::::::::#####:::::::::::::::::::::::::::::::::#:::::#:::::::
      ::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
    PICTURE
    expect(picture(0, 6, 60, 9, &window.call(on_close: -> {}))).to eq(title)
    expect(picture(0, 35, 60, 9, &window.call)).to eq(body.map { |row| row.tr("#", "_") })
    expect(picture(0, 35, 60, 9, [move(55, 39)], &window.call)).to eq(body)

    # Without a button to close it, the other one is at the edge.
    minus = title.map { |row| ":" * 46 + row[28, 14] }.map.with_index { |row, index| title[index][0, 28] + row[28..] }
    expect(picture(0, 6, 60, 9, &window.call)).to eq(minus)
    plus = minus.each_with_index.map { |row, index| index.between?(1, 7) ? row.dup.tap { |copy| copy[49] = "#" } : row }
    expect(picture(0, 6, 60, 9, [press(52, 11)], [release(52, 11)], &window.call)).to eq(plus)
    expect(picture(0, 22, 60, 22, &window.call).uniq).to eq(["." * 60])

    # A dialog cannot be folded.
    ui.layout = { "I" => { "x" => 0, "y" => 0, "width" => 80, "height" => 66, "collapsed" => false } }
    expect(picture(0, 6, 80, 9, &window.call(modal: true))).to eq(minus.map { |row| "#{row[0, 28]}#{":" * 52}" })
  end

  it "draws the arrow of a combo box, which cuts off its text" do
    arrow = <<~PICTURE.lines(chomp: true)
      ------------------
      ----#######-------
      -----#####--------
      ------###---------
      -------#----------
      ------------------
    PICTURE
    draw = ->(g) { g.combo("##mode", "-" * 20, ["-" * 20], width: 60) }
    # The dashes of the text have a gap between them.
    expect(picture(0, 8, 60, 6, &draw)).to eq(arrow.each_with_index.map { |row, index| (index == 2 ? "------#{"#####-" * 6}" : "-" * 42) + row })
  end

  it "draws the bars and the handles of sliders" do
    bar = ["_" * 40] * 4
    filled = ["@" * 10 + "_" * 30] * 4
    clear = "." * 41
    slider = picture(0, 11, 41, 14) { |g| g.slider("##a", 15, 10..30, width: 40) }
    expect(slider).to eq([clear, *filled.map { |row| "#{row}." }, *[clear] * 9])
    expect(picture(0, 12, 40, 4) { |g| g.slider("##a", 10, 10..30, width: 40) }).to eq(bar)
    expect(picture(0, 12, 40, 4) { |g| g.slider("##a", 10, 1..10_000, width: 40, logarithmic: true) }).to eq(filled)

    range = <<~PICTURE.lines(chomp: true)
      .........................................
      .........###.................###.........
      .........###.................###.........
      _________###@@@@@@@@@@@@@@@@@###_________
      _________###@@@@@@@@@@@@@@@@@###_________
      _________###@@@@@@@@@@@@@@@@@###_________
      _________###@@@@@@@@@@@@@@@@@###_________
      .........###.................###.........
      .........###.................###.........
      .........................................
    PICTURE
    expect(picture(0, 9, 40, 10) { |g| g.range_slider("##a", 15..25, 10..30, width: 40) }).to eq(range.map { |row| row[0, 40] })
  end

  it "draws the selected, the hovered, and the visible part of the options of a list" do
    draw = ->(g) { g.list_box("##list", "I", ["I", "", "", ""], rows: 2, width: 40) }
    letter = <<~PICTURE.lines(chomp: true)
      @@@,,,,,#####,,,,,,,,,,,,,,,,,,,,,,,____
      @@@,,,,,,,#,,,,,,,,,,,,,,,,,,,,,,,,,____
      @@@,,,,,,,#,,,,,,,,,,,,,,,,,,,,,,,,,____
      @@@,,,,,,,#,,,,,,,,,,,,,,,,,,,,,,,,,____
      @@@,,,,,,,#,,,,,,,,,,,,,,,,,,,,,,,,,____
      @@@,,,,,,,#,,,,,,,,,,,,,,,,,,,,,,,,,____
      @@@,,,,,#####,,,,,,,,,,,,,,,,,,,,,,,____
      @@@,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,____
    PICTURE
    first = [*[letter.last] * 7, *letter, *[letter.last] * 7]
    # Two of the four options are visible, so the mark at the right has half of the height.
    expect(picture(0, 0, 40, 45, &draw)).to eq([*first, *["," * 40] * 22, "." * 40])
    expect(picture(0, 22, 41, 22, [move(39, 43)], &draw)).to eq(["#{"=" * 40}."] * 22)
    expect(picture(0, 0, 40, 44, [move(5, 30), { type: :scroll, dy: -9 }], [move(300, 0)], &draw)).to eq([*["," * 40] * 22, *["#{"," * 36}____"] * 22])
  end

  it "draws the cursor and the selection of a text field" do
    text = "I"
    draw = ->(g) { text = g.input_text("##a", text, width: 24) }
    empty = "," * 24
    letter = <<~PICTURE.lines(chomp: true)
      ,,,,#####,,,,,,,,,,,,,,,
      ,,,,,,#,,,,,,,,,,,,,,,,,
      ,,,,,,#,,,,,,,,,,,,,,,,,
      ,,,,,,#,,,,,,,,,,,,,,,,,
      ,,,,,,#,,,,,,,,,,,,,,,,,
      ,,,,,,#,,,,,,,,,,,,,,,,,
      ,,,,#####,,,,,,,,,,,,,,,
    PICTURE
    rows = [*[empty] * 7, *letter, *[empty] * 8, "." * 24]
    expect(picture(0, 0, 24, 23, &draw)).to eq(rows)

    with_cursor = rows.each_with_index.map { |row, y| y.between?(4, 19) ? row.dup.tap { |copy| copy[10] = "#" } : row }
    expect(picture(0, 0, 24, 23, [press(20, 5)], [release(20, 5)], &draw)).to eq(with_cursor)
    selected = with_cursor.each_with_index.map { |row, y| y.between?(3, 18) ? row[0, 4] + row[4, 6].tr(",", "=") + row[10..] : row }
    expect(picture(0, 0, 24, 23, [{ type: :key_press, key: :a, modifiers: [:control] }], &draw)).to eq(selected)
  end

  it "draws the lines, the hint, and the visible part of a text area" do
    text = "I\nI"
    draw = ->(g) { text = g.text_area("##a", text, rows: 2, width: 24, hint: "I I") }
    empty = "," * 24
    letter = <<~PICTURE.lines(chomp: true)
      ,,,,#####,,,,,,,,,,,,,,,
      ,,,,,,#,,,,,,,,,,,,,,,,,
      ,,,,,,#,,,,,,,,,,,,,,,,,
      ,,,,,,#,,,,,,,,,,,,,,,,,
      ,,,,,,#,,,,,,,,,,,,,,,,,
      ,,,,,,#,,,,,,,,,,,,,,,,,
      ,,,,#####,,,,,,,,,,,,,,,
    PICTURE
    # Two lines of 13 pixels between margins of 4.
    lines = [*[empty] * 5, *letter, *[empty] * 6, *letter, *[empty] * 9, "." * 24]
    expect(picture(0, 0, 24, 35, &draw)).to eq(lines)
    cursor = lines.each_with_index.map { |row, y| y.between?(17, 29) ? row.dup.tap { |copy| copy[10] = "#" } : row }
    expect(picture(0, 0, 24, 35, [press(20, 20)], [release(20, 20)], &draw)).to eq(cursor)
    # The line break counts as four pixels of the selection.
    selected = cursor.each_with_index.map do |row, y|
      width = y.between?(3, 15) ? 10 : 6
      y.between?(3, 28) ? row[0, 4] + row[4, width].tr(",", "=") + row[4 + width..] : row
    end
    expect(picture(0, 0, 24, 35, [{ type: :key_press, key: :a, modifiers: [:control] }], &draw)).to eq(selected)

    # The hint is paler, so it has another color. It is too wide for one line.
    ui.frame(events: [press(300, 100)], &draw)
    text = ""
    expect(picture(0, 0, 24, 35, &draw)).to eq(lines.map { |row| row.tr("#", "!") })

    # Six lines need 86 pixels, of which 34 are visible, so the mark has 34 * 34 / 86 pixels.
    text = "\n" * 5
    expect(picture(0, 0, 24, 35, &draw)).to eq([*["#{"," * 20}____"] * 13, *[empty] * 21, "." * 24])
    expect(picture(0, 0, 24, 34, [move(5, 5), { type: :scroll, dy: -9 }], &draw)).to eq([*[empty] * 20, *["#{"," * 20}____"] * 13, empty])
  end

  it "draws a hint in a text field where its text would be" do
    hint = picture(0, 0, 24, 22) { |g| g.input_text("##a", "", width: 24, hint: "I") }
    text = picture(0, 0, 24, 22) { |g| g.input_text("##b", "I", width: 24) }
    expect(hint).to eq(text.map { |row| row.tr("#", "!") })
  end

  it "shows an edited color beside its sliders" do
    [[3, 64], [4, 88]].each do |channels, height|
      rows = picture(67, 0, 24, height + 1) { |g| g.color_edit("##tint#{channels}", ui.theme[:accent].first(channels), width: 60) }
      expect(rows).to eq([*[".#{"@" * 22}."] * height, "." * 24])
    end
  end

  it "draws progress bars and separators" do
    rows = picture(0, 0, 202, 20) do |g|
      g.progress_bar(0.25, width: 40)
      g.separator
    end
    expect(rows).to eq([*[("+" * 10 + "~" * 30).ljust(202, ".")] * 8, *["." * 202] * 8, "#{"|" * 201}.", *["." * 202] * 3])
    expect([-1, 2].map { |value| picture(0, 0, 41, 1) { |g| g.progress_bar(value, width: 40) } }).to eq([["#{"~" * 40}."], ["#{"+" * 40}."]])
  end

  it "draws a tooltip below the pointer, and above it at the lower edge" do
    box = <<~PICTURE.lines(chomp: true)
      %%%%%%%%%%%%%%%%%%
      %%%%%%%%%%%%%%%%%%
      %%%%%%%%%%%%%%%%%%
      %%%%%%%%%%%%%%%%%%
      %%%%%%#####%%%%%%%
      %%%%%%%%#%%%%%%%%%
      %%%%%%%%#%%%%%%%%%
      %%%%%%%%#%%%%%%%%%
      %%%%%%%%#%%%%%%%%%
      %%%%%%%%#%%%%%%%%%
      %%%%%%#####%%%%%%%
      %%%%%%%%%%%%%%%%%%
      %%%%%%%%%%%%%%%%%%
      %%%%%%%%%%%%%%%%%%
      %%%%%%%%%%%%%%%%%%
      %%%%%%%%%%%%%%%%%%
      %%%%%%%%%%%%%%%%%%
      %%%%%%%%%%%%%%%%%%
      %%%%%%%%%%%%%%%%%%
      %%%%%%%%%%%%%%%%%%
    PICTURE
    draw = lambda do |g|
      g.button("##wide", width: 320, height: 200)
      g.tooltip("I", delay: 0)
    end
    framed = ["=" * 20, *box.map { |row| "=#{row}=" }, "=" * 20]
    expect(picture(27, 57, 20, 22, [], [move(20, 50)], &draw)).to eq(framed)
    expect(picture(27, 155, 20, 22, [move(20, 180)], &draw)).to eq(framed)
    expect(picture(301, 57, 19, 22, [move(310, 50)], &draw)).to eq(framed.map { |row| row[0, 19] })
  end

  it "opens the lists of a menu and of a context menu below their place" do
    list = <<~PICTURE.lines(chomp: true)
      ,,,,,,,,#####,,,,,,,,,,,,,,,
      ,,,,,,,,,,#,,,,,,,,,,,,,,,,,
      ,,,,,,,,,,#,,,,,,,,,,,,,,,,,
      ,,,,,,,,,,#,,,,,,,,,,,,,,,,,
      ,,,,,,,,,,#,,,,,,,,,,,,,,,,,
      ,,,,,,,,,,#,,,,,,,,,,,,,,,,,
      ,,,,,,,,#####,,,,,,,,,,,,,,,
    PICTURE
    list = [*["," * 28] * 7, *list, *["," * 28] * 8].map { |row| "#{row}." }
    menu = ->(g) { g.menu("I" => ["I"], "II" => ["I"]) }
    title = <<~PICTURE.lines(chomp: true)
      --------#####-----------------#####-#####--------.
      ----------#---------------------#-----#----------.
      ----------#---------------------#-----#----------.
      ----------#---------------------#-----#----------.
      ----------#---------------------#-----#----------.
      ----------#---------------------#-----#----------.
      --------#####-----------------#####-#####--------.
    PICTURE
    expect(picture(0, 7, 51, 7, &menu)).to eq(title.map { |row| row.sub(/-\.\z/, "--.") })
    expect(picture(22, 22, 29, 23, [press(30, 10)], [release(300, 100)], &menu)).to eq([*list, "." * 29])

    row = lambda do |g|
      g.tree_node("##row")
      g.context_menu(["I"])
    end
    clicked = { button_name: :right, button: 1 }
    expect(picture(50, 10, 29, 22, [press(50, 10, **clicked)], [move(300, 100)], &row).map { |line| line[0, 28] }).to eq(list.map { |line| line[0, 28] })
  end

  it "shades everything behind a dialog in the center" do
    picture(0, 0, 1, 1) { nil }
    rows = picture(0, 0, 320, 200) { |g| g.window("", width: 120, height: 60, modal: true) { nil } }
    expect(rows.values_at(0, 69, 130, 199)).to eq(["?" * 320] * 4)
    expect(rows[70]).to eq("#{"?" * 100}#{":" * 120}#{"?" * 100}")
    expect(rows[92]).to eq("#{"?" * 100}#{"." * 120}#{"?" * 100}")
  end

  it "makes room for every widget and what it draws beside it" do
    image = Tessel::Image.new(30, 20, fill: "#ffffff")
    sizes = {
      button: [100, 24], checkbox: [150, 24], radio: [150, 24], header: [200, 24], tree: [160, 22], combo: [160, 24],
      list: [160, 136], tabs: [48, 28], slider: [160, 24], logarithmic: [160, 24], range: [160, 24], drag: [160, 24],
      color: [190, 72], field: [180, 26], area: [180, 90], number: [180, 26], progress: [160, 16], image: [30, 28],
      separator: [0, 8], spacing: [0, 8], label: [6, 24], lines: [6, 33], plot: [160, 44], bars: [160, 44], empty: [160, 44],
      menu: [22, 24], captioned: [160 + 8 + 6, 44]
    }
    draw = {
      button: ->(g) { g.button("I") }, checkbox: ->(g) { g.checkbox("I", true) }, radio: ->(g) { g.radio("I", 1, 1) },
      header: ->(g) { g.collapsing_header("I") }, tree: ->(g) { g.tree_node("I") }, combo: ->(g) { g.combo("I", 1, [1]) },
      list: ->(g) { g.list_box("##I", 1, [1]) }, tabs: ->(g) { g.tabs("I", 1, [1, 2]) }, slider: ->(g) { g.slider("I", 1, 0..2) },
      logarithmic: ->(g) { g.slider("I", 1, 1..2, logarithmic: true) }, range: ->(g) { g.range_slider("I", 1..2, 0..3) },
      drag: ->(g) { g.drag("I", 1) }, color: ->(g) { g.color_edit("I", [1, 2, 3]) }, field: ->(g) { g.input_text("##I", "") },
      area: ->(g) { g.text_area("##I", "") }, number: ->(g) { g.input_number("##I", 1, range: 0..2) },
      progress: ->(g) { g.progress_bar(1) }, image: ->(g) { g.image(image) }, separator: ->(g) { g.separator },
      spacing: ->(g) { g.spacing }, label: ->(g) { g.label("I") }, lines: ->(g) { g.label("I\nI") },
      plot: ->(g) { g.plot_lines("##I", [1, 2]) }, bars: ->(g) { g.plot_bars("##I", [1, 2]) }, empty: ->(g) { g.plot_lines("##I", []) },
      menu: ->(g) { g.menu("I" => []) }, captioned: ->(g) { g.plot_lines("I", [1, 2]) }
    }
    places = draw.transform_values do |widget|
      ui.frame do |g|
        g.indent(30)
        widget.call(g)
        g.label("below")
      end
      below = ui.draw_list.commands.last
      ui.frame do |g|
        g.indent(30)
        widget.call(g)
        g.same_line
        g.label("beside")
      end
      beside = ui.draw_list.commands.last
      [[beside[2], beside[3]], [below[2], below[3]]]
    end
    # A color has several rows, and the next widget goes beside the last one.
    expect(places).to eq(sizes.to_h { |name, (width, height)| [name, [[[width + 10, 110].max + 30, name == :color ? 48 : 0], [30, height]]] })
  end

  it "makes room for long labels" do
    label = "M" * 50
    # A letter has six pixels, and six are free behind the text.
    widths = {
      button: ->(g) { g.button(label) }, checkbox: ->(g) { g.checkbox(label, true) }, radio: ->(g) { g.radio(label, 1, 1) },
      header: ->(g) { g.collapsing_header(label) }, tree: ->(g) { g.tree_node(label) }
    }.transform_values do |widget|
      ui.frame do |g|
        widget.call(g)
        g.same_line
        g.label("beside")
      end
      ui.draw_list.commands.last[2] - 10
    end
    expect(widths).to eq(button: 312, checkbox: 330, radio: 330, header: 330, tree: 330)
  end

  it "draws disabled widgets halfway between their color and that of a window" do
    ui.theme(window: [100, 50, 0, 90], text: [200, 100, 50, 250])
    ui.frame do |g|
      g.disabled do
        g.label("one")
        g.label("two", color: [0, 0, 10, 200])
      end
    end
    expect(ui.draw_list.commands.map(&:last)).to eq([[150, 75, 25, 250], [50, 25, 5, 200]])
  end

  it "keeps the size of boxes and arrows in a higher row, and moves them to its middle" do
    large = Class.new(SimpleDelegator) { def ascent = 30; def line_height = 40 }.new(Glyphic.default)
    marks = lambda do |font, widget|
      context = Twiddle::Context.new(theme: theme, font: font)
      context.frame(&widget)
      context.draw_list.commands.select { |command| %i[rect fill_rect line].include?(command[0]) && [theme[:text], theme[:accent]].include?(command.last) }
    end
    [
      ->(g) { g.checkbox("I", true) }, ->(g) { g.radio("I", 1, 1) }, ->(g) { g.combo("I", 1, [1, 2]) },
      ->(g) { g.collapsing_header("I") }, ->(g) { g.tree_node("I") { nil } }, ->(g) { g.window("I", on_close: -> {}) { nil } }
    ].each do |widget|
      expected = marks.call(Glyphic.default, widget).map do |name, x, y, *rest|
        name == :line ? [name, x, y + 11, rest[0], rest[1] + 11, rest[2]] : [name, x, y + 11, *rest]
      end
      expect(expected).not_to be_empty
      expect(marks.call(large, widget)).to eq(expected)
    end
  end

  describe "a list of shapes" do
    def draw(width, height, &block)
      ui.draw_list.instance_eval(&block)
      ui.render(Tessel::Image.new(width, height, fill: [0, 0, 0, 255])).bytes.unpack("N*").map { |color| color == 255 ? "." : "#" }.join.scan(/.{#{width}}/)
    end

    it "takes the nearest pixels for a line in every direction" do
      { [0, 0, 7, 2] => %w[##...... ..####.. ......##], [0, 0, 7, 0] => %w[########], [0, 0, 3, 3] => %w[#... .#.. ..#. ...#], [0, 0, 1, 5] => %w[#. #. #. .# .# .#] }.each do |(*from, x, y), rows|
        { [*from, x, y] => rows, [0, y, x, 0] => rows.reverse, [x, 0, 0, y] => rows.map(&:reverse) }.each do |line, expected|
          context = Twiddle::Context.new
          context.draw_list.line(*line, [255, 255, 255, 255])
          image = context.render(Tessel::Image.new(x + 1, y + 1, fill: [0, 0, 0, 255]))
          expect(image.bytes.unpack("N*").map { |color| color == 255 ? "." : "#" }.join.scan(/.{#{x + 1}}/)).to eq(expected), line.inspect
        end
      end
    end

    it "ends at the clip, and a clip at the one around it" do
      white = [255, 255, 255, 255]
      rows = draw(6, 5) do
        push_clip(1, 1, 3, 3)
        push_clip(2, 0, 9, 3)
        fill_rect(0, 0, 6, 5, white)
        pop_clip
        line(0, 3, 5, 3, white)
        line(1, 0, 1, 4, white)
        pop_clip
        fill_rect(5, 4, 1, 1, white)
      end
      expect(rows).to eq(%w[...... .###.. .###.. .###.. .....#])
    end

    it "stretches an image that has only the width or the height of its place" do
      image = Tessel::Image.new(2, 2, fill: [255, 255, 255, 255])
      rows = draw(5, 5) do
        image(image, 0, 0, 5, 2)
        image(image, 0, 0, 2, 5)
      end
      expect(rows).to eq(%w[##### ##### ##... ##... ##...])
    end
  end
end
