# resumo.pdf: os dados da pessoa em texto claro (LGPD, Art. 19). Mostra o
# cadastro, cada registro ligado a ela e as mensagens, no idioma da conta.
class DataExports::Person::Summary
  include ConversationExports::PdfFonts
  include ConversationExports::PdfLayout

  PANEL = { bg: 'F9FAFB', border: 'E4E7EC' }.freeze
  PERSON = { bg: 'F2F4F7', border: 'E4E7EC' }.freeze
  COMPANY = { bg: 'EAF3FF', border: 'C8DEFA' }.freeze
  INTERNAL = { bg: 'FFF8E1', border: 'F3D58A' }.freeze
  # Campos com valor fixo do sistema, que têm tradução. Texto livre sai como está.
  CODED = %i[contact_type channel status priority origin provider direction reason type kind source matched_by
             temperature field from to].freeze
  MAX_TEXT = 5000

  # archive: DataExports::Person::Archive
  def initialize(archive)
    @archive = archive
  end

  def render
    @pdf = Prawn::Document.new(page_size: 'A4', margin: [40, 40, 50, 40], info: { Title: t('title'), Creator: 'Chatwoot', Producer: 'Chatwoot' })
    setup_fonts
    draw_cover
    draw_section(:person, [@archive.person])
    @archive.sections.each { |name, rows| draw_section(name, rows) }
    draw_transcript
    draw_section(:not_included, @archive.not_included)
    draw_page_numbers
    @pdf.render
  end

  private

  def t(key, **)
    I18n.t("person_exports.#{key}", **)
  end

  def draw_cover
    @pdf.formatted_text [frag(t('title'), size: 18, bold: true)]
    @pdf.move_down 4
    line = t('summary.intro', account: @archive.account.name, time: time_label(Time.current), export: @archive.export_id)
    @pdf.formatted_text [frag(line, size: 9, color: palette(:body))], leading: 2
    @pdf.move_down 4
    @pdf.formatted_text [frag(t('summary.totals', messages: @archive.messages_count, files: @archive.files_count), size: 9,
                                                                                                                   color: palette(:body))]
    @pdf.move_down 14
  end

  def heading(title, count = nil)
    @pdf.start_new_page if @pdf.cursor < 150
    @pdf.move_down 8
    frags = [frag(title, size: 12, bold: true)]
    frags << frag("  #{count}", size: 9, color: palette(:muted)) if count
    @pdf.formatted_text frags
    @pdf.move_down 6
  end

  # Seção vazia aparece com "nada guardado": quem lê sabe que foi procurado.
  def draw_section(name, rows)
    heading(t("sections.#{name}"), (rows.size unless name == :person))
    return muted(t('summary.empty')) if rows.empty?

    rows.each { |row| draw_bubble([text_block(row_frags(row), leading: 2.5, split: true)], PANEL, :left, @pdf.bounds.width) }
  end

  def muted(text)
    @pdf.formatted_text [frag(text, size: 9, color: palette(:muted))]
  end

  def row_frags(row)
    lines = row.filter_map do |key, value|
      text = value_text(key, value)
      [frag("#{t("fields.#{key}")}: ", size: 9, bold: true, color: palette(:body)), frag(text, size: 9)] if text.present?
    end
    lines.flat_map { |line| [*line, frag("\n", size: 9)] }[0..-2].presence || [frag('—')]
  end

  def value_text(key, value)
    case value
    when true, false then t("values.#{value}")
    when Time, DateTime, ActiveSupport::TimeWithZone then time_label(value)
    when Hash then value.map { |name, item| "#{name}: #{value_text(nil, item)}" }.join(' · ')
    when Array then value.map { |item| value_text(nil, item) }.join(', ')
    else plain_text(key, value)
    end
  end

  def plain_text(key, value)
    CODED.include?(key) && value.present? ? t("values.#{value}", default: value.to_s) : value.to_s.truncate(MAX_TEXT)
  end

  def time_label(time)
    local = time.in_time_zone(@archive.time_zone)
    "#{local.strftime(t('summary.time_format'))} (UTC#{local.formatted_offset})"
  end

  # --- Mensagens ---------------------------------------------------------------

  def draw_transcript
    heading(t('sections.conversations'))
    return muted(t('summary.empty')) if @archive.transcript.empty?

    @archive.transcript.each { |item| draw_item(item) }
    muted(t('summary.truncated', count: DataExports::Person::Archive::MAX_TRANSCRIPT, file: t('files.data'))) if @archive.truncated_transcript?
  end

  def draw_item(item)
    return draw_conversation(item[:conversation]) if item.key?(:conversation)
    return heading(t('summary.other_conversations')) if item.key?(:other_conversations)

    draw_message(item)
  end

  def draw_conversation(row)
    @pdf.start_new_page if @pdf.cursor < 120
    @pdf.move_down 6
    title = "#{t('fields.conversation')} ##{row[:number]}"
    blocks = [text_block([frag(title, size: 10.5, bold: true)]), space(4), text_block(row_frags(row.except(:number)), leading: 2.5, split: true)]
    draw_bubble(blocks, PANEL, :left, @pdf.bounds.width)
  end

  def draw_message(row)
    blocks = [message_header(row)]
    blocks.push(space(4), text_block([frag(row[:content].truncate(MAX_TEXT), size: 9.5)], leading: 2, split: true)) if row[:content].present?
    extra = row.slice(:deleted, :edited, :previous_content, :template, :email, :ad, :submitted_values).compact
    blocks.push(space(4), text_block(row_frags(extra), leading: 2, split: true)) if extra.any?
    Array(row[:attachments]).each { |file| blocks.push(space(4), attachment_block(file)) }
    place_message(row, blocks)
  end

  def place_message(row, blocks)
    draw_bubble(blocks, bubble_colors(row), row[:direction] == 'incoming' ? :left : :right, (@pdf.bounds.width * 0.85).round)
  end

  def message_header(row)
    left = [frag(row[:author_name].presence || t("authors.#{row[:author]}"), size: 9, bold: true)]
    left << frag("  #{t("authors.#{row[:author]}")}", size: 7.5, color: palette(:muted)) if row[:author_name].present?
    left << frag("  #{t('summary.internal')}", size: 7.5, bold: true, color: palette(:warn)) if row[:internal]
    pair_block(left, [frag(time_label(row[:created_at]), size: 7.5, color: palette(:muted))])
  end

  def attachment_block(file)
    name = file[:name] || file[:title] || file[:url] || [file[:latitude], file[:longitude]].compact.join(', ')
    where = file[:file] || (t("values.#{file[:reason]}") if file[:reason])
    text = ["#{t('summary.attachment')}: #{name}", where].compact_blank.join(' · ')
    frags = [frag(text, size: 8, color: palette(:brand))]
    frags << frag("\n#{t('summary.transcription')}: #{file[:transcription].truncate(MAX_TEXT)}", size: 8.5) if file[:transcription]
    text_block(frags, leading: 2, split: true)
  end

  def bubble_colors(row)
    return INTERNAL if row[:internal]

    row[:direction] == 'incoming' ? PERSON : COMPANY
  end

  def draw_page_numbers
    total = @pdf.page_count
    (1..total).each do |page|
      @pdf.go_to_page(page)
      label = "#{t('title')} · #{t('summary.page', page: page, total: total)}"
      @pdf.formatted_text_box([frag(label, size: 7, color: palette(:muted))], at: [0, -16], width: @pdf.bounds.width, height: 10, align: :right)
    end
  end
end
