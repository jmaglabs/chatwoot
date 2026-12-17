# Peças de desenho do PDF da auditoria (Prawn): blocos medidos antes de
# desenhar, para que balões e cartões tenham fundo e borda do tamanho certo.
#
# Um bloco é texto, par de textos (esquerda e direita), etiquetas, imagem,
# espaço ou cartão com outros blocos dentro. O balão mede os blocos, desenha o
# fundo e depois o conteúdo. Se não couber no fim da página, vai inteiro para a
# próxima; se for maior que uma página, o texto da mensagem é dividido entre
# páginas e cada pedaço ganha o seu fundo.
# Código de desenho chama muitos métodos do Prawn em sequência; por isso a
# métrica de complexidade (AbcSize) fica desligada aqui.
# rubocop:disable Metrics/AbcSize
module ConversationExports::PdfLayout # rubocop:disable Metrics/ModuleLength
  Block = Struct.new(:type, :data)

  PAD_X = 10
  PAD_Y = 8
  RADIUS = 7
  GAP = 7
  CARD_PAD = 8
  CARD_BAR = 3
  TAG_HEIGHT = 13
  # Menor sobra de página que vale começar um pedaço de texto dividido.
  MIN_SPLIT = 40

  private

  # --- Construção dos blocos ---------------------------------------------

  def frag(text, style = {})
    styles = []
    styles << :bold if style[:bold]
    styles << :italic if style[:italic]
    fragment = { text: safe(text), size: style[:size] || 9, color: style[:color] || palette(:ink), styles: styles }
    fragment[:font] = style[:font] if style[:font]
    fragment[:character_spacing] = style[:spacing] if style[:spacing]
    fragment
  end

  def text_block(frags, options = {})
    Block.new(:text, { frags: Array(frags), leading: options[:leading] || 1.5, align: options[:align] || :left,
                       split: options[:split] || false })
  end

  def pair_block(left, right)
    Block.new(:pair, { left: left, right: right })
  end

  def space(height)
    Block.new(:space, { height: height })
  end

  # tags: [[texto, cor do texto, cor do fundo], ...]
  def tags_block(tags)
    Block.new(:tags, { tags: tags })
  end

  def card_block(blocks, colors = {})
    Block.new(:card, { blocks: blocks, bg: colors[:bg] || 'FFFFFF', border: colors[:border] || palette(:line),
                       bar: colors[:bar] })
  end

  def image_block(bytes, fit)
    image, info = @pdf.build_image_object(StringIO.new(bytes))
    width, height = info.calc_image_dimensions(fit: fit)
    Block.new(:image, { image: image, info: info, width: width, height: height })
  end

  # --- Medidas -------------------------------------------------------------

  def measure(block, width)
    case block.type
    when :text then text_height(block.data[:frags], width, block.data[:leading])
    when :pair then pair_heights(block, width).max
    when :tags then TAG_HEIGHT
    when :card then card_inner_heights(block, width).sum + (CARD_PAD * 2)
    else block.data[:height]
    end
  end

  def text_height(frags, width, leading = 0)
    @pdf.height_of_formatted(copy(frags), width: width, leading: leading)
  end

  def pair_heights(block, width)
    right_width = pair_right_width(block, width)
    [text_height(block.data[:left], width - right_width - 8), text_height(block.data[:right], right_width)]
  end

  def pair_right_width(block, width)
    natural = block.data[:right].sum { |f| @pdf.width_of(f[:text], size: f[:size], style: f[:styles].include?(:bold) ? :bold : :normal) }
    [natural + 2, width * 0.55].min
  end

  def card_inner_width(block, width)
    width - (CARD_PAD * 2) - (block.data[:bar] ? CARD_BAR + 4 : 0)
  end

  def card_inner_heights(block, width)
    inner = card_inner_width(block, width)
    block.data[:blocks].map { |b| measure(b, inner) }
  end

  def copy(frags)
    frags.map(&:dup)
  end

  # --- Desenho ---------------------------------------------------------------

  def draw_block(block, left, width, height)
    top = @pdf.cursor
    case block.type
    when :text then draw_text(block, [left, top], width, height)
    when :pair then draw_pair(block, [left, top], width)
    when :tags then draw_tags(block.data[:tags], [left, top], width)
    when :image then @pdf.embed_image(block.data[:image], block.data[:info], at: [left, top], width: block.data[:width],
                                                                             height: block.data[:height])
    when :card then draw_card(block, [left, top], width, height)
    end
    @pdf.move_cursor_to(top - height)
  end

  def draw_text(block, at, width, height)
    @pdf.formatted_text_box(copy(block.data[:frags]), at: at, width: width, height: height + 2, overflow: :truncate,
                                                      leading: block.data[:leading], align: block.data[:align])
  end

  def draw_pair(block, at, width)
    x, top = at
    right_width = pair_right_width(block, width)
    @pdf.formatted_text_box(copy(block.data[:left]), at: [x, top], width: width - right_width - 8, overflow: :expand)
    @pdf.formatted_text_box(copy(block.data[:right]), at: [x + width - right_width, top], width: right_width,
                                                      align: :right, overflow: :expand)
  end

  def draw_tags(tags, at, width)
    x, top = at
    limit = x + width
    tags.each do |label, color, background|
      text = safe(label)
      tag_width = [@pdf.width_of(text, size: 6.5, style: :bold) + 12, limit - x].min
      break if tag_width < 20

      panel([x, top, tag_width, TAG_HEIGHT - 2], bg: background, radius: 5)
      @pdf.formatted_text_box([{ text: text, size: 6.5, color: color, styles: [:bold] }], at: [x + 6, top - 3],
                                                                                          width: tag_width - 10, height: 9, overflow: :truncate)
      x += tag_width + 4
    end
  end

  def draw_card(block, at, width, height)
    x, top = at
    panel([x, top, width, height], bg: block.data[:bg], border: block.data[:border], radius: 5)
    if block.data[:bar]
      @pdf.fill_color block.data[:bar]
      @pdf.fill_rounded_rectangle [x + 4, top - 5], CARD_BAR, height - 10, 1.5
    end
    inner_x = x + CARD_PAD + (block.data[:bar] ? CARD_BAR + 4 : 0)
    inner = card_inner_width(block, width)
    @pdf.move_cursor_to(top - CARD_PAD)
    block.data[:blocks].zip(card_inner_heights(block, width)).each { |b, h| draw_block(b, inner_x, inner, h) }
  end

  # box: [x, topo, largura, altura]
  def panel(box, colors)
    x, top, width, height = box
    radius = colors[:radius] || RADIUS
    @pdf.fill_color colors[:bg]
    @pdf.fill_rounded_rectangle [x, top], width, height, radius
    if colors[:border]
      @pdf.line_width 0.6
      @pdf.stroke_color colors[:border]
      @pdf.stroke_rounded_rectangle [x, top], width, height, radius
    end
    @pdf.fill_color palette(:ink)
  end

  # --- Balão -------------------------------------------------------------------

  # Desenha os blocos num balão com fundo. align: :left, :right ou :center.
  def draw_bubble(blocks, colors, align, width)
    inner = width - (PAD_X * 2)
    pending = blocks.map { |block| [block, measure(block, inner)] }
    total = pending.sum(&:last) + (PAD_Y * 2)
    @pdf.start_new_page if total > @pdf.cursor && total <= @pdf.bounds.height
    x = bubble_x(align, width)
    draw_bubble_part(pending, colors, [x, width]) until pending.empty?
    @pdf.move_down GAP
  end

  def draw_bubble_part(pending, colors, geometry)
    x, width = geometry
    placed, used = take_page(pending, width - (PAD_X * 2))
    return @pdf.start_new_page if placed.empty? && !fresh_page?

    placed, used = force_first(pending) if placed.empty?
    panel([x, @pdf.cursor, width, used + (PAD_Y * 2)], colors)
    @pdf.move_down PAD_Y
    placed.each { |block, height| draw_block(block, x + PAD_X, width - (PAD_X * 2), height) }
    @pdf.move_down PAD_Y
    @pdf.start_new_page if pending.any?
  end

  def take_page(pending, inner)
    avail = @pdf.cursor - (PAD_Y * 2)
    placed = []
    used = 0
    while (item = pending.first)
      block, height = item
      if used + height <= avail
        placed << pending.shift
        used += height
      else
        used += split_into(pending, placed, inner, avail - used) if splittable?(block, avail - used)
        break
      end
    end
    [placed, used]
  end

  def splittable?(block, room)
    block.type == :text && block.data[:split] && room >= MIN_SPLIT
  end

  # Divide o primeiro bloco de texto: o que cabe vai para esta página, o resto
  # fica na fila. Devolve a altura usada.
  def split_into(pending, placed, inner, room)
    block = pending.first.first
    box = Prawn::Text::Formatted::Box.new(copy(block.data[:frags]), document: @pdf, at: [0, 0], width: inner, height: room,
                                                                    leading: block.data[:leading])
    leftover = box.render(dry_run: true)
    return 0 if leftover.empty? || box.height.zero?

    placed << [block, box.height]
    rest = Block.new(:text, block.data.merge(frags: leftover))
    pending[0] = [rest, measure(rest, inner)]
    box.height
  end

  # Bloco maior que uma página inteira (não acontece com os tamanhos usados):
  # desenha assim mesmo, cortado, para não travar.
  def force_first(pending)
    item = pending.shift
    height = [item.last, @pdf.cursor - (PAD_Y * 2)].min
    [[[item.first, height]], height]
  end

  def fresh_page?
    @pdf.cursor >= @pdf.bounds.height - 1
  end

  def bubble_x(align, width)
    case align
    when :right then @pdf.bounds.width - width
    when :center then (@pdf.bounds.width - width) / 2.0
    else 0
    end
  end
end
# rubocop:enable Metrics/AbcSize
