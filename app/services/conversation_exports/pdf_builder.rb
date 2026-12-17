require 'prawn'

# Monta o PDF da conversa para auditoria (Prawn), a partir de
# ConversationExports::Content: capa com os dados do registro, mensagens em
# balões (cliente à esquerda, empresa à direita, eventos ao centro), separadas
# por dia, com número, data, hora e fuso, autor, direção, entrega e IDs; anexos
# em cartões com SHA-256 e miniatura; verificação de integridade no fim e
# rodapé em todas as páginas com a paginação e o SHA-256 do conteúdo.
# Código de desenho chama muitos métodos do Prawn em sequência; por isso a
# métrica de complexidade (AbcSize) fica desligada aqui.
# rubocop:disable Metrics/AbcSize
class ConversationExports::PdfBuilder # rubocop:disable Metrics/ClassLength
  include ConversationExports::PdfLayout

  FONT_DIR = Rails.root.join('vendor/fonts')
  FONT = 'Inter'.freeze
  FALLBACK_FONT = 'DejaVuSans'.freeze
  EMOJI_FONT = 'NotoEmoji'.freeze
  MONO_FONT = 'DejaVuSansMono'.freeze

  PALETTE = {
    ink: '101828', body: '344054', muted: '667085', faint: '98A2B3', line: 'E4E7EC', surface: 'F9FAFB',
    navy: '0E2A47', navy_text: 'B9CBE0', brand: '175CD3', alert: 'B42318', warn: 'B54708', ok: '067647'
  }.freeze
  BUBBLES = {
    inbound: { bg: 'F2F4F7', border: 'E4E7EC' }, outbound: { bg: 'EAF3FF', border: 'C8DEFA' },
    bot: { bg: 'F4F1FF', border: 'DDD5FB' }, note: { bg: 'FFF8E1', border: 'F3D58A' },
    deleted: { bg: 'FEF3F2', border: 'FCC9C4' }, activity: { bg: 'F2F4F7' },
    panel: { bg: 'F9FAFB', border: 'E4E7EC' }
  }.freeze
  ROLE_COLORS = { 'customer' => '344054', 'agent' => '175CD3', 'bot' => '6941C6', 'ai' => '6941C6' }.freeze
  # [texto, fundo]
  STATUS_COLORS = { 'open' => %w[067647 DCFAE6], 'resolved' => %w[175CD3 D1E9FF], 'pending' => %w[B54708 FEF0C7] }.freeze
  TAG_COLORS = { note: %w[B54708 FEF0C7], template: %w[175CD3 D1E9FF], edited: %w[B54708 FEF0C7],
                 deleted: %w[B42318 FEE4E2] }.freeze
  DELIVERY_COLORS = { 'read' => '067647', 'failed' => 'B42318' }.freeze
  BUBBLE_RATIO = 0.8
  # Miniatura de até 260×200 pontos.
  THUMBNAIL_FIT = [260, 200].freeze
  INVISIBLE = /[\u200d\ufe0e\ufe0f]/
  PRIVATE_USE = /[\u{E000}-\u{F8FF}\u{F0000}-\u{10FFFF}]/

  def initialize(content)
    @content = content
    @export = content.export
    @conversation = content.conversation
  end

  def render
    I18n.with_locale(@export.locale) do
      @pdf = Prawn::Document.new(page_size: 'A4', page_layout: :portrait, margin: [46, 40, 58, 40], info: document_info)
      setup_fonts
      draw_cover
      draw_messages
      draw_closing
      draw_page_marks
      @pdf.render
    end
  end

  private

  def t(key, **)
    I18n.t("conversation_exports.pdf.#{key}", **)
  end

  def palette(name)
    PALETTE.fetch(name)
  end

  def document_info
    {
      Title: "#{t('title')} ##{@conversation.display_id}",
      Author: @export.user&.name.to_s,
      Creator: 'Chatwoot (JMAG Labs)',
      Producer: 'Chatwoot (JMAG Labs)',
      CreationDate: Time.current
    }
  end

  # Inter (a fonte do Chatwoot) no texto; DejaVu Sans como reserva para
  # símbolos que a Inter não tem; Noto Emoji (monocromática) para emojis;
  # DejaVu Sans Mono nos hashes.
  def setup_fonts
    @pdf.font_families.update(
      FONT => font_family('inter/Inter-Regular.ttf', 'inter/Inter-SemiBold.ttf', 'inter/Inter-Italic.ttf'),
      FALLBACK_FONT => font_family('dejavu/DejaVuSans.ttf', 'dejavu/DejaVuSans-Bold.ttf'),
      EMOJI_FONT => font_family('noto-emoji/NotoEmoji-Regular.ttf'),
      MONO_FONT => font_family('dejavu/DejaVuSansMono.ttf')
    )
    @fallback_glyphs = [@pdf.find_font(FALLBACK_FONT), @pdf.find_font(EMOJI_FONT)]
    @pdf.fallback_fonts([FALLBACK_FONT, EMOJI_FONT])
    @pdf.font(FONT)
    @base_font = @pdf.font
    @pdf.font_size(9)
  end

  def font_family(normal, bold = normal, italic = normal)
    { normal: FONT_DIR.join(normal).to_s, bold: FONT_DIR.join(bold).to_s, italic: FONT_DIR.join(italic).to_s,
      bold_italic: FONT_DIR.join(bold).to_s }
  end

  # Caracteres que nenhuma das fontes desenha viram o código Unicode entre
  # colchetes, para o texto continuar fiel ao original. Seletores de variação
  # e o "junta-emoji" (ZWJ) não têm desenho próprio e saem do texto.
  def safe(text)
    text.to_s.unicode_normalize(:nfc).gsub(/\r\n?/, "\n").gsub(INVISIBLE, '').chars
        .chunk_while { |a, b| missing?(a) == missing?(b) }.map do |chars|
      next chars.join unless missing?(chars.first)

      "[#{chars.map { |c| format('U+%04X', c.ord) }.join(' ')}]"
    end.join
  end

  def missing?(char)
    return false if char == "\n" || char == "\t"
    # Private-use code points have no standard meaning; fonts may draw arbitrary icons there.
    return true if char.match?(PRIVATE_USE)

    !@base_font.glyph_present?(char) && @fallback_glyphs.none? { |font| font.glyph_present?(char) }
  end

  def time_label(time)
    return '—' if time.blank?

    local = time.in_time_zone(@export.time_zone)
    "#{local.strftime(t('time_format'))} (UTC#{local.formatted_offset})"
  end

  # --- Capa ----------------------------------------------------------------

  def draw_cover
    draw_band
    draw_counts
    section(t('sections.details'))
    draw_details
    section(t('sections.messages'))
  end

  def draw_band
    width = @pdf.bounds.width
    top = @pdf.cursor
    panel([0, top, width, 88], bg: palette(:navy), radius: 10)
    pill_width = draw_status_pill(width, top)
    band_text([frag(t('title'), size: 18, bold: true, color: 'FFFFFF')], [18, top - 16], width - pill_width - 50)
    band_text([frag(band_subtitle, size: 9.5, color: 'FFFFFF')], [18, top - 42], width - 36)
    band_text([frag(t('subtitle'), size: 7.5, color: palette(:navy_text))], [18, top - 60], width - 36)
    @pdf.move_cursor_to(top - 88 - 14)
  end

  def band_subtitle
    "#{t('header.conversation')} ##{@conversation.display_id} · #{@content.inbox.name} · #{@content.channel_label} · " \
      "#{@conversation.account.name}"
  end

  def band_text(frags, at, width)
    @pdf.formatted_text_box(frags, at: at, width: width, height: 22, overflow: :shrink_to_fit, min_font_size: 6)
  end

  def draw_status_pill(width, top)
    label = safe(status_label)
    color, background = STATUS_COLORS.fetch(@conversation.status.to_s, %w[344054 EAECF0])
    pill_width = @pdf.width_of(label, size: 8, style: :bold) + 20
    panel([width - 18 - pill_width, top - 16, pill_width, 18], bg: background, radius: 9)
    @pdf.formatted_text_box([{ text: label, size: 8, styles: [:bold], color: color }], at: [width - 18 - pill_width, top - 20.5],
                                                                                       width: pill_width, align: :center)
    pill_width
  end

  def draw_counts
    @pdf.formatted_text [frag(t('header.messages'), size: 7.5, bold: true, color: palette(:muted), spacing: 0.4)]
    @pdf.move_down 5
    x = 0
    top = @pdf.cursor
    count_chips.each do |number, label|
      chip_width = @pdf.width_of(number, size: 9, style: :bold) + @pdf.width_of(" #{label}", size: 8) + 20
      if x.positive? && x + chip_width > @pdf.bounds.width
        x = 0
        top -= 26
      end
      panel([x, top, chip_width, 20], bg: palette(:surface), border: palette(:line), radius: 10)
      @pdf.formatted_text_box([frag(number, size: 9, bold: true), frag(" #{label}", size: 8, color: palette(:muted))],
                              at: [x + 10, top - 5.5], width: chip_width - 12, height: 12)
      x += chip_width + 6
    end
    @pdf.move_cursor_to(top - 20 - 16)
  end

  def count_chips
    counts = @content.counts
    chips = [[@content.total.to_s, t('counts.total', count: @content.total)]]
    chips + %w[customer agent bot ai system private].filter_map do |key|
      [counts[key].to_s, t("counts.#{key}")] if counts[key].positive?
    end
  end

  def section(title)
    @pdf.start_new_page if @pdf.cursor < 90
    @pdf.formatted_text [frag(title.upcase, size: 7.5, bold: true, color: palette(:muted), spacing: 0.8)]
    @pdf.move_down 3
    @pdf.stroke_color palette(:line)
    @pdf.line_width 0.6
    @pdf.stroke_horizontal_rule
    @pdf.move_down 10
  end

  def draw_details
    width = @pdf.bounds.width
    column = (width - 24 - 18) / 2.0
    rows = detail_rows.map do |cells|
      cell_width = cells.one? ? width - 24 : column
      [cells, cell_width, cells.map { |label, value| detail_height(label, value, cell_width) }.max]
    end
    height = rows.sum(&:last) + ((rows.size - 1) * 9) + 24
    panel([0, @pdf.cursor, width, height], BUBBLES[:panel])
    @pdf.move_down 12
    rows.each { |cells, cell_width, row_height| draw_detail_row(cells, cell_width, row_height, column) }
    @pdf.move_down 3 + 16
  end

  def draw_detail_row(cells, cell_width, row_height, column)
    top = @pdf.cursor
    cells.each_with_index do |(label, value), index|
      @pdf.formatted_text_box(detail_frags(label, value), at: [12 + (index * (column + 18)), top], width: cell_width,
                                                          height: row_height + 2, leading: 1.5)
    end
    @pdf.move_cursor_to(top - row_height - 9)
  end

  def detail_frags(label, value)
    [frag("#{label}\n", size: 7, bold: true, color: palette(:muted), spacing: 0.2), frag(value.presence || '—', size: 9)]
  end

  def detail_height(label, value, width)
    text_height(detail_frags(label, value), width, 1.5)
  end

  def detail_rows
    account = @conversation.account
    [
      [[t('header.account'), "#{account.name} (ID #{account.id})"],
       [t('header.inbox'), "#{@content.inbox.name} · #{t('header.channel')}: #{@content.channel_label}"]],
      [[t('header.conversation'), conversation_line], [t('header.created_at'), time_label(@conversation.created_at)]],
      [[t('header.contact'), contact_line(@content.contact)], [t('header.contact_source_id'), @content.contact_source_id]],
      [[t('header.assignee'), assignee_line], [t('header.period'), period_line]],
      [[t('header.filter'), filter_line], [t('header.private_notes'), private_line]],
      [[t('header.exported_by'), exported_by_line]],
      [[t('header.time_zone'), zone_line], [t('header.export_id'), "##{@export.id}"]]
    ]
  end

  def conversation_line
    "##{@conversation.display_id} (ID #{@conversation.id}) · #{t('header.status')}: #{status_label}"
  end

  def private_line
    @export.include_private? ? t('header.private_included') : t('header.private_excluded')
  end

  def zone_line
    zone = @export.time_zone
    "#{zone.tzinfo.name} (UTC#{Time.current.in_time_zone(zone).formatted_offset})"
  end

  def status_label
    t("statuses.#{@conversation.status}", default: @conversation.status.to_s)
  end

  def contact_line(contact)
    return '—' if contact.blank?

    [contact.name.presence, contact.phone_number.presence, contact.email.presence, "ID #{contact.id}"].compact.join(' · ')
  end

  def assignee_line
    [@content.user_label(@conversation.assignee), @conversation.team&.name].compact.join(' · ').presence || t('header.unassigned')
  end

  def period_line
    return t('header.no_messages') if @content.first_at.blank?

    "#{time_label(@content.first_at)} → #{time_label(@content.last_at)}"
  end

  def filter_line
    return t('header.all_messages') if @export.since.blank? && @export.until_time.blank?

    "#{@export.since ? time_label(@export.since) : '…'} → #{@export.until_time ? time_label(@export.until_time) : '…'}"
  end

  def exported_by_line
    user = @export.user
    who = user ? [user.name, user.email].compact_blank.join(' · ') : t('header.unknown_user')
    "#{who} · #{t('header.requested_at')} #{time_label(@export.created_at)} · #{t('header.generated_at')} #{time_label(generated_at)}"
  end

  def generated_at
    @generated_at ||= Time.current
  end

  # --- Mensagens ---------------------------------------------------------

  # each_entry também calcula o SHA-256 do conteúdo; com 0 mensagens ele cobre
  # só o cabeçalho, então precisa rodar mesmo assim.
  def draw_messages
    if @content.total.zero?
      draw_bubble([text_block([frag(t('header.no_messages'), size: 9, color: palette(:muted))], align: :center)],
                  BUBBLES[:panel], :left, @pdf.bounds.width)
    end
    @content.each_entry { |entry| draw_entry(entry) }
  end

  def draw_entry(entry)
    message = entry.message
    draw_day(message.created_at)
    return draw_activity(entry) if message.activity?

    width = (@pdf.bounds.width * BUBBLE_RATIO).round
    draw_bubble(entry_blocks(entry), BUBBLES[bubble_style(entry)], message.incoming? ? :left : :right, width)
  end

  def bubble_style(entry)
    message = entry.message
    return :deleted if deleted?(message)
    return :note if message.private?
    return :inbound if message.incoming?

    %w[bot ai].include?(entry.author_role) ? :bot : :outbound
  end

  def entry_blocks(entry)
    message = entry.message
    blocks = [header_block(entry)]
    tags = entry_tags(message)
    blocks.push(space(5), tags_block(tags)) if tags.any?
    blocks.concat(body_blocks(message))
    blocks.concat(referral_blocks(message.content_attributes&.dig('referral')))
    entry.attachments.each { |info| blocks.push(space(6), attachment_card(info)) }
    blocks.push(space(6), meta_block(entry))
  end

  def header_block(entry)
    role = t("roles.#{entry.author_role}")
    color = ROLE_COLORS.fetch(entry.author_role, palette(:body))
    left = if entry.author_name.present?
             [frag(entry.author_name, size: 9, bold: true, color: color), frag("  #{role}", size: 7.5, color: palette(:muted))]
           else
             [frag(role, size: 9, bold: true, color: color)]
           end
    right = [frag("##{entry.position}", size: 7.5, bold: true, color: palette(:muted)),
             frag(" · #{time_label(entry.message.created_at)}", size: 7.5, color: palette(:muted))]
    pair_block(left, right)
  end

  def entry_tags(message)
    attrs = message.content_attributes || {}
    tags = []
    tags << [t('labels.private_note'), *TAG_COLORS[:note]] if message.private?
    tags << ["#{t('labels.template')}: #{template_name(message)}", *TAG_COLORS[:template]] if template_name(message)
    tags << [t('labels.deleted'), *TAG_COLORS[:deleted]] if deleted?(message)
    tags << [t('labels.edited'), *TAG_COLORS[:edited]] if truthy?(attrs['is_edited']) && !deleted?(message)
    tags
  end

  def template_name(message)
    params = message.additional_attributes&.dig('template_params')
    return unless params.is_a?(Hash)

    [params['name'], params['language']].compact_blank.join(' · ').presence || '—'
  end

  def body_blocks(message)
    if deleted?(message)
      note = t('labels.deleted_note', time: time_label(message.updated_at))
      return [space(5), text_block([frag(note, size: 8.5, italic: true, color: palette(:alert))])]
    end

    text = message.content.presence || placeholder(message)
    blocks = text ? [space(5), text_block([frag(text, size: 9.5)], leading: 2, split: true)] : []
    blocks.concat(edited_blocks(message.content_attributes || {}))
  end

  def edited_blocks(attrs)
    return [] unless truthy?(attrs['is_edited'])

    previous = [frag("#{t('labels.previous_content')}: ", size: 8, bold: true, color: palette(:warn)),
                frag(attrs['previous_content'].presence || '—', size: 8, italic: true, color: palette(:body))]
    [space(5), text_block(previous, split: true)]
  end

  def deleted?(message)
    truthy?((message.content_attributes || {})['deleted'])
  end

  def placeholder(message)
    return if message.attachments.any?
    return if message.text?

    "[#{t('labels.content_type')}: #{message.content_type}]"
  end

  def truthy?(value)
    ActiveModel::Type::Boolean.new.cast(value) == true
  end

  def meta_block(entry)
    message = entry.message
    frags = []
    delivery = delivery_label(message)
    if delivery
      frags << frag(delivery, size: 7, bold: true, color: DELIVERY_COLORS.fetch(message.status.to_s, palette(:body)))
      frags << frag(' · ', size: 7, color: palette(:faint))
    end
    details = [direction_label(message), kind_label(entry.kind), *message_ids(message)]
    frags << frag(details.join(' · '), size: 7, color: palette(:muted))
    text_block(frags)
  end

  def message_ids(message)
    ids = ["ID #{message.id}"]
    ids << "#{t('labels.provider_id')}: #{message.source_id}" if message.source_id.present?
    ids
  end

  def kind_label(kind)
    "#{t('labels.kind')}: #{t("kinds.#{kind}", default: kind.to_s.humanize)}"
  end

  def direction_label(message)
    return t('directions.note') if message.private?

    t("directions.#{message.message_type}", default: message.message_type.to_s)
  end

  def delivery_label(message)
    return unless (message.outgoing? || message.template?) && !message.private?

    label = t("delivery.#{message.status}", default: message.status.to_s)
    error = message.content_attributes&.dig('external_error')
    message.failed? && error.present? ? "#{label}: #{error}" : label
  end

  def draw_activity(entry)
    message = entry.message
    text = safe(message.content.presence || placeholder(message) || '—')
    meta = ["##{entry.position}", time_label(message.created_at), t("roles.#{entry.author_role}"), direction_label(message),
            kind_label(entry.kind), "ID #{message.id}"].join(' · ')
    natural = [@pdf.width_of(text.lines.max_by(&:size).to_s, size: 8.5), @pdf.width_of(safe(meta), size: 7)].max
    width = [natural + (PAD_X * 2) + 8, @pdf.bounds.width * BUBBLE_RATIO].min
    blocks = [text_block([frag(text, size: 8.5, color: palette(:body))], align: :center, split: true), space(2),
              text_block([frag(meta, size: 7, color: palette(:faint))], align: :center)]
    draw_bubble(blocks, BUBBLES[:activity], :center, width)
  end

  # Separador com o dia, sempre que a data (no fuso da exportação) muda.
  def draw_day(time)
    local = time.in_time_zone(@export.time_zone)
    return if local.to_date == @last_day

    @last_day = local.to_date
    @pdf.start_new_page if @pdf.cursor < 90
    label = safe(day_label(local))
    width = @pdf.bounds.width
    label_width = @pdf.width_of(label, size: 7.5, style: :bold) + 24
    middle = @pdf.cursor - 7
    @pdf.stroke_color palette(:line)
    @pdf.line_width 0.6
    @pdf.stroke_line [0, middle], [(width - label_width) / 2, middle]
    @pdf.stroke_line [(width + label_width) / 2, middle], [width, middle]
    @pdf.formatted_text_box([frag(label, size: 7.5, bold: true, color: palette(:muted))], at: [(width - label_width) / 2, @pdf.cursor - 2],
                                                                                          width: label_width, align: :center)
    @pdf.move_down 22
  end

  def day_label(local)
    t('day_format', weekday: t('weekdays')[local.wday], day: local.day, month: t('months')[local.month - 1], year: local.year)
  end

  # --- Anúncio e anexos ------------------------------------------------------

  def referral_blocks(referral)
    return [] unless referral.is_a?(Hash) && referral.present?

    lines = [text_block([frag(t('labels.ad_card'), size: 7.5, bold: true, color: palette(:brand))])]
    lines.push(space(3), labeled_block('ad_headline', referral['headline'], size: 9, bold: true)) if referral['headline'].present?
    lines.push(space(2), labeled_block('ad_body', referral['body'], size: 8.5, color: palette(:body))) if referral['body'].present?
    details = referral_details(referral)
    lines.push(space(3), text_block([frag(details, size: 7.5, color: palette(:muted))], split: true)) if details.present?
    card = card_block(lines, bar: palette(:brand))
    # Cartão não se divide entre páginas: se o anúncio for muito grande, sai sem cartão para não cortar texto.
    measure(card, bubble_inner_width) > @pdf.bounds.height / 2 ? [space(6), *lines] : [space(6), card]
  end

  def labeled_block(label_key, value, style)
    text_block([frag("#{t("labels.#{label_key}")}: ", size: style[:size], bold: true, color: palette(:muted)), frag(value, style)],
               split: true)
  end

  def bubble_inner_width
    (@pdf.bounds.width * BUBBLE_RATIO) - (PAD_X * 2)
  end

  def referral_details(referral)
    { 'source_type' => 'ad_source', 'source_id' => 'ad_id', 'media_type' => 'ad_media', 'source_url' => 'ad_url' }
      .filter_map { |key, label| "#{t("labels.#{label}")}: #{referral[key]}" if referral[key].present? }.join(' · ')
  end

  def attachment_card(info)
    blocks = case info.file_type.to_s
             when 'location' then location_blocks(info)
             when 'contact' then info.byte_size.nil? ? shared_contact_blocks(info) : file_blocks(info)
             else file_blocks(info)
             end
    card_block(blocks)
  end

  def file_blocks(info)
    blocks = [text_block([frag("#{attachment_kind(info)}  ", size: 7.5, bold: true, color: palette(:muted)),
                          frag(info.filename.presence || t('labels.no_name'), size: 9, bold: true)]),
              space(2), text_block([frag(attachment_line(info), size: 7.5, color: info.unavailable ? palette(:alert) : palette(:muted))])]
    blocks.push(space(3), hash_block('SHA-256', info.sha256, 7)) if info.sha256
    blocks.concat(thumbnail_blocks(info))
    blocks.concat(link_blocks(info.external_url))
  end

  def hash_block(label, hash, size)
    text_block([frag("#{label}  ", size: size, bold: true, color: palette(:muted)),
                frag(hash, size: size, color: palette(:body), font: MONO_FONT)])
  end

  def thumbnail_blocks(info)
    if info.thumbnail
      [space(6), image_block(info.thumbnail, THUMBNAIL_FIT)]
    elsif info.unavailable && info.file_type.to_s == 'image'
      [space(3), text_block([frag(t('labels.image_unavailable'), size: 8, color: palette(:alert))])]
    else
      []
    end
  rescue StandardError => e
    Rails.logger.warn("Conversation export #{@export.id}: thumbnail skipped (#{e.class})")
    [space(3), text_block([frag(t('labels.thumbnail_unavailable'), size: 7.5, color: palette(:muted))])]
  end

  def location_blocks(info)
    lat, long = info.coordinates
    parts = ["#{lat}, #{long}", info.fallback_title].compact_blank
    [text_block([frag("#{t('attachment_kinds.location')}  ", size: 7.5, bold: true, color: palette(:muted)),
                 frag(parts.join(' · '), size: 9)])] + link_blocks(info.external_url)
  end

  def shared_contact_blocks(info)
    [text_block([frag("#{t('attachment_kinds.contact')}  ", size: 7.5, bold: true, color: palette(:muted)),
                 frag(info.fallback_title.presence || '—', size: 9)])]
  end

  def link_blocks(url)
    return [] if url.blank?

    [space(3), text_block([frag("#{t('labels.url')}: #{url}", size: 7, color: palette(:muted))])]
  end

  def attachment_kind(info)
    t("attachment_kinds.#{info.file_type}", default: t('labels.attachment'))
  end

  def attachment_line(info)
    parts = [info.content_type, human_size(info.byte_size)]
    parts << t('labels.unavailable') if info.unavailable
    parts << t('labels.no_file') if info.byte_size.nil? && info.external_url.blank? && !info.unavailable
    parts.compact.join(' · ').presence || '—'
  end

  def human_size(bytes)
    return if bytes.nil?

    ActiveSupport::NumberHelper.number_to_human_size(bytes, locale: I18n.locale) + " (#{bytes} bytes)"
  end

  # --- Fim, cabeçalho e rodapé das páginas ----------------------------------------

  def draw_closing
    @pdf.move_down 6
    @pdf.start_new_page if @pdf.cursor < 220
    section(t('integrity.title'))
    blocks = [text_block([frag(t('integrity.content_hash_label'), size: 7.5, bold: true, color: palette(:muted))]), space(3),
              text_block([frag(@content.content_sha256, size: 9.5, font: MONO_FONT)]), space(8),
              text_block([frag(t('integrity.content_hash_help'), size: 8, color: palette(:body))], leading: 2), space(5),
              text_block([frag(t('integrity.file_hash'), size: 8, color: palette(:body))], leading: 2), space(5),
              text_block([frag(t('integrity.unicode'), size: 7.5, color: palette(:muted))], leading: 2)]
    draw_bubble(blocks, BUBBLES[:panel].merge(radius: 8), :left, @pdf.bounds.width)
    draw_stamp
  end

  def draw_stamp
    @pdf.move_down 6
    stamp = t('integrity.stamp', time: time_label(generated_at), export: @export.id, conversation: @conversation.display_id,
                                 total: @content.total)
    @pdf.formatted_text [frag(t('integrity.end'), size: 9, bold: true, color: palette(:ink))], align: :center
    @pdf.move_down 2
    @pdf.formatted_text [frag(stamp, size: 7.5, color: palette(:muted))], align: :center
  end

  def draw_page_marks
    total = @pdf.page_count
    (1..total).each do |page|
      @pdf.go_to_page(page)
      draw_running_header if page > 1
      draw_footer(page, total)
    end
  end

  def draw_running_header
    width = @pdf.bounds.width
    top = @pdf.bounds.top + 26
    left = "#{t('title')} · #{t('footer.conversation')} ##{@conversation.display_id}"
    @pdf.formatted_text_box([frag(left, size: 7, bold: true, color: palette(:muted))], at: [0, top], width: width * 0.6, height: 10)
    @pdf.formatted_text_box([frag(@conversation.account.name, size: 7, color: palette(:faint))], at: [width * 0.6, top],
                                                                                                 width: width * 0.4, height: 10, align: :right)
    @pdf.stroke_color palette(:line)
    @pdf.line_width 0.6
    @pdf.stroke_line [0, top - 14], [width, top - 14]
  end

  def draw_footer(page, total)
    width = @pdf.bounds.width
    top = -12
    @pdf.stroke_color palette(:line)
    @pdf.line_width 0.6
    @pdf.stroke_line [0, top], [width, top]
    left = "#{t('footer.conversation')} ##{@conversation.display_id} · #{t('footer.export')} ##{@export.id}"
    @pdf.formatted_text_box([frag(left, size: 7, color: palette(:muted))], at: [0, top - 7], width: width * 0.6, height: 10)
    @pdf.formatted_text_box([frag(t('footer.page', page: page, total: total), size: 7, bold: true, color: palette(:muted))],
                            at: [width * 0.6, top - 7], width: width * 0.4, height: 10, align: :right)
    @pdf.formatted_text_box([frag("#{t('footer.content_hash')}: ", size: 6.5, color: palette(:faint)),
                             frag(@content.content_sha256, size: 6.5, color: palette(:muted), font: MONO_FONT)],
                            at: [0, top - 19], width: width, height: 10)
  end
end
# rubocop:enable Metrics/AbcSize
