require 'prawn'

# Monta o PDF da conversa para auditoria (Prawn), a partir de
# ConversationExports::Content: cabeçalho, mensagens numeradas em ordem com
# data, hora e fuso, anexos com SHA-256, miniatura e link, carimbo final e
# rodapé em todas as páginas com a paginação e o SHA-256 do conteúdo.
class ConversationExports::PdfBuilder # rubocop:disable Metrics/ClassLength
  FONT_DIR = Rails.root.join('vendor/fonts')
  FONT = 'DejaVuSans'.freeze
  EMOJI_FONT = 'NotoEmoji'.freeze
  MUTED = '666666'.freeze
  ACCENT = '1F4E79'.freeze
  PRIVATE_COLOR = '9A6700'.freeze
  ALERT_COLOR = 'B42318'.freeze
  # Miniatura de até 320×280 px (em pontos do PDF).
  THUMBNAIL_FIT = [240, 210].freeze
  INVISIBLE = /[\u200d\ufe0e\ufe0f]/

  def initialize(content)
    @content = content
    @export = content.export
    @conversation = content.conversation
  end

  def render
    I18n.with_locale(@export.locale) do
      @pdf = Prawn::Document.new(page_size: 'A4', page_layout: :portrait, margin: [40, 40, 56, 40], info: document_info)
      setup_fonts
      draw_header
      draw_messages
      draw_closing
      draw_footers
      @pdf.render
    end
  end

  private

  def t(key, **)
    I18n.t("conversation_exports.pdf.#{key}", **)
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

  # DejaVu Sans cobre o UTF-8 comum; Noto Emoji (monocromática) entra como
  # reserva para os emojis.
  def setup_fonts
    dejavu = FONT_DIR.join('dejavu')
    emoji = FONT_DIR.join('noto-emoji/NotoEmoji-Regular.ttf').to_s
    @pdf.font_families.update(
      FONT => { normal: dejavu.join('DejaVuSans.ttf').to_s, bold: dejavu.join('DejaVuSans-Bold.ttf').to_s },
      EMOJI_FONT => { normal: emoji, bold: emoji }
    )
    @emoji_font = @pdf.find_font(EMOJI_FONT)
    @pdf.fallback_fonts([EMOJI_FONT])
    @pdf.font(FONT)
    @base_font = @pdf.font
    @pdf.font_size(9.5)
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

    !@base_font.glyph_present?(char) && !@emoji_font.glyph_present?(char)
  end

  def time_label(time)
    return '—' if time.blank?

    local = time.in_time_zone(@export.time_zone)
    "#{local.strftime(t('time_format'))} (UTC#{local.formatted_offset})"
  end

  # --- Cabeçalho ---------------------------------------------------------

  def draw_header
    @pdf.text safe(t('title')), size: 16, style: :bold, color: ACCENT
    @pdf.text safe(t('subtitle')), size: 9, color: MUTED
    @pdf.move_down 10
    header_rows.each { |label, value| field(label, value) }
    @pdf.move_down 6
    @pdf.stroke_color 'BBBBBB'
    @pdf.stroke_horizontal_rule
    @pdf.move_down 10
  end

  def header_rows
    conversation_rows + export_rows
  end

  def conversation_rows
    account = @conversation.account
    [
      [t('header.account'), "#{account.name} (ID #{account.id})"],
      [t('header.inbox'), "#{@content.inbox.name} · #{t('header.channel')}: #{@content.channel_label}"],
      [t('header.conversation'), conversation_line],
      [t('header.created_at'), time_label(@conversation.created_at)],
      [t('header.contact'), contact_line(@content.contact)],
      [t('header.contact_source_id'), @content.contact_source_id],
      [t('header.assignee'), assignee_line],
      [t('header.period'), period_line]
    ]
  end

  def conversation_line
    "##{@conversation.display_id} (ID #{@conversation.id}) · #{t('header.status')}: #{status_label}"
  end

  def export_rows
    zone = @export.time_zone
    [
      [t('header.filter'), filter_line],
      [t('header.private_notes'), @export.include_private? ? t('header.private_included') : t('header.private_excluded')],
      [t('header.messages'), counts_line],
      [t('header.exported_by'), exported_by_line],
      [t('header.time_zone'), "#{zone.tzinfo.name} (UTC#{Time.current.in_time_zone(zone).formatted_offset})"],
      [t('header.export_id'), "##{@export.id}"]
    ]
  end

  def field(label, value)
    @pdf.formatted_text [{ text: "#{safe(label)}: ", styles: [:bold] }, { text: safe(value.presence || '—') }], leading: 1.5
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

  def counts_line
    counts = @content.counts
    parts = %w[customer agent bot ai system private].filter_map do |key|
      "#{t("counts.#{key}")}: #{counts[key]}" if counts[key].positive?
    end
    parts.empty? ? @content.total.to_s : "#{@content.total} (#{parts.join(', ')})"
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
    @pdf.text(safe(t('header.no_messages')), color: MUTED) if @content.total.zero?
    @content.each_entry { |entry| draw_entry(entry) }
  end

  def draw_entry(entry)
    message = entry.message
    @pdf.start_new_page if @pdf.cursor < 60
    @pdf.formatted_text meta_line(entry), size: 8.5
    @pdf.indent(10) do
      draw_body(entry)
      draw_referral(message.content_attributes&.dig('referral'))
      entry.attachments.each { |attachment| draw_attachment(attachment) }
      draw_ids(message)
    end
    @pdf.move_down 5
    @pdf.stroke_color 'E5E5E5'
    @pdf.stroke_horizontal_rule
    @pdf.move_down 6
  end

  def meta_line(entry)
    message = entry.message
    parts = [{ text: "##{entry.position} · ", styles: [:bold], color: MUTED },
             { text: safe(time_label(message.created_at)), styles: [:bold] }, { text: " · #{safe(author_label(entry))}", color: ACCENT }]
    parts << { text: " · #{safe(direction_label(message))}", color: MUTED }
    delivery = delivery_label(message)
    parts << { text: " · #{safe(delivery)}", color: message.failed? ? ALERT_COLOR : MUTED } if delivery
    parts << { text: " · #{safe(t('labels.private_note'))}", styles: [:bold], color: PRIVATE_COLOR } if message.private?
    parts << { text: " · #{safe(kind_label(entry.kind))}", color: MUTED }
    parts
  end

  def draw_ids(message)
    ids = ["ID #{message.id}"]
    ids << "#{t('labels.provider_id')}: #{message.source_id}" if message.source_id.present?
    @pdf.text safe(ids.join(' · ')), size: 7, color: MUTED
  end

  def kind_label(kind)
    "#{t('labels.kind')}: #{t("kinds.#{kind}", default: kind.to_s.humanize)}"
  end

  def author_label(entry)
    role = t("roles.#{entry.author_role}")
    entry.author_name.present? ? "#{role}: #{entry.author_name}" : role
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

  def draw_body(entry)
    message = entry.message
    attrs = message.content_attributes || {}
    return draw_deleted(message) if truthy?(attrs['deleted'])

    draw_template(message)
    text = message.content.presence || placeholder(message)
    @pdf.text safe(text), color: message.activity? ? MUTED : '000000' if text
    draw_edited(attrs) if truthy?(attrs['is_edited'])
  end

  def draw_template(message)
    params = message.additional_attributes&.dig('template_params')
    return unless params.is_a?(Hash)

    name = [params['name'], params['language']].compact_blank.join(' · ')
    @pdf.text safe("#{t('labels.template')}: #{name.presence || '—'}"), size: 8.5, style: :bold, color: ACCENT
  end

  def draw_deleted(message)
    @pdf.text safe("#{t('labels.deleted')} (#{t('labels.recorded_at')} #{time_label(message.updated_at)})"), color: ALERT_COLOR, style: :bold
  end

  def draw_edited(attrs)
    @pdf.text safe("#{t('labels.edited')} #{t('labels.previous_content')}: #{attrs['previous_content'].presence || '—'}"),
              size: 8.5, color: PRIVATE_COLOR
  end

  def placeholder(message)
    return if message.attachments.any?
    return if message.text?

    "[#{t('labels.content_type')}: #{message.content_type}]"
  end

  def truthy?(value)
    ActiveModel::Type::Boolean.new.cast(value) == true
  end

  def draw_referral(referral)
    return unless referral.is_a?(Hash) && referral.present?

    @pdf.move_down 3
    @pdf.text safe(t('labels.ad_card')), size: 8.5, style: :bold, color: ACCENT
    { 'headline' => 'ad_headline', 'body' => 'ad_body', 'source_type' => 'ad_source', 'source_id' => 'ad_id',
      'source_url' => 'ad_url', 'media_type' => 'ad_media' }.each do |key, label|
      next if referral[key].blank?

      @pdf.text safe("#{t("labels.#{label}")}: #{referral[key]}"), size: 8.5
    end
  end

  def draw_attachment(info)
    @pdf.move_down 3
    return draw_location(info) if info.file_type.to_s == 'location'
    return draw_shared_contact(info) if info.file_type.to_s == 'contact' && info.byte_size.nil?

    draw_file(info)
  end

  def draw_file(info)
    @pdf.text safe("#{attachment_kind(info)}: #{attachment_line(info)}"), size: 8.5
    @pdf.text safe("SHA-256: #{info.sha256}"), size: 7.5, color: MUTED if info.sha256
    draw_thumbnail(info.thumbnail) if info.thumbnail
    @pdf.text safe(t('labels.image_unavailable')), size: 8, color: ALERT_COLOR if info.unavailable && info.file_type.to_s == 'image'
    draw_link(info.external_url)
  end

  def attachment_kind(info)
    t("attachment_kinds.#{info.file_type}", default: t('labels.attachment'))
  end

  def draw_location(info)
    lat, long = info.coordinates
    parts = ["#{lat}, #{long}", info.fallback_title].compact_blank
    @pdf.text safe("#{t('attachment_kinds.location')}: #{parts.join(' · ')}"), size: 8.5
    draw_link(info.external_url)
  end

  def draw_shared_contact(info)
    @pdf.text safe("#{t('attachment_kinds.contact')}: #{info.fallback_title.presence || '—'}"), size: 8.5
  end

  def draw_link(url)
    return if url.blank?

    @pdf.text safe("#{t('labels.url')}: #{url}"), size: 7, color: MUTED
  end

  def attachment_line(info)
    parts = [info.filename.presence || t('labels.no_name'), info.content_type, human_size(info.byte_size)]
    parts << t('labels.unavailable') if info.unavailable
    parts << t('labels.no_file') if info.byte_size.nil? && info.external_url.blank? && !info.unavailable
    parts.compact.join(' · ')
  end

  def human_size(bytes)
    return if bytes.nil?

    ActiveSupport::NumberHelper.number_to_human_size(bytes, locale: I18n.locale) + " (#{bytes} bytes)"
  end

  def draw_thumbnail(bytes)
    @pdf.start_new_page if @pdf.cursor < THUMBNAIL_FIT.last + 10
    @pdf.move_down 3
    @pdf.image StringIO.new(bytes), fit: THUMBNAIL_FIT
    @pdf.move_down 4
  rescue StandardError => e
    Rails.logger.warn("Conversation export #{@export.id}: thumbnail skipped (#{e.class})")
    @pdf.text safe(t('labels.thumbnail_unavailable')), size: 7.5, color: MUTED
  end

  # --- Fim e rodapé -------------------------------------------------------

  def draw_closing
    @pdf.start_new_page if @pdf.cursor < 150
    @pdf.move_down 10
    @pdf.text safe(t('integrity.title')), style: :bold, color: ACCENT
    @pdf.text safe(t('integrity.content_hash', hash: @content.content_sha256)), size: 8.5
    @pdf.text safe(t('integrity.file_hash')), size: 8.5
    @pdf.text safe(t('integrity.unicode')), size: 8.5, color: MUTED
    @pdf.move_down 8
    stamp = t('integrity.stamp', time: time_label(generated_at), export: @export.id, conversation: @conversation.display_id,
                                 total: @content.total)
    @pdf.text safe(stamp), style: :bold
  end

  def draw_footers
    total = @pdf.page_count
    (1..total).each do |page|
      @pdf.go_to_page(page)
      @pdf.bounding_box([0, -8], width: @pdf.bounds.width, height: 40) do
        @pdf.stroke_color 'BBBBBB'
        @pdf.stroke_horizontal_rule
        @pdf.move_down 4
        left = "#{t('footer.conversation')} ##{@conversation.display_id} · #{t('footer.export')} ##{@export.id}"
        @pdf.text safe("#{left} · #{t('footer.page', page: page, total: total)}"), size: 7.5, color: MUTED
        @pdf.text "#{safe(t('footer.content_hash'))}: #{@content.content_sha256}", size: 7.5, color: MUTED
      end
    end
  end
end
