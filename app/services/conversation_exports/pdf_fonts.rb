require 'prawn'

# Fontes, cores e texto seguro dos PDFs gerados com Prawn (auditoria de conversa
# e dados da pessoa). Quem inclui guarda o documento em @pdf.
module ConversationExports::PdfFonts
  FONT_DIR = Rails.root.join('vendor/fonts')
  FONT = 'Inter'.freeze
  FALLBACK_FONT = 'DejaVuSans'.freeze
  EMOJI_FONT = 'NotoEmoji'.freeze
  MONO_FONT = 'DejaVuSansMono'.freeze

  PALETTE = {
    ink: '101828', body: '344054', muted: '667085', faint: '98A2B3', line: 'E4E7EC', surface: 'F9FAFB',
    navy: '0E2A47', navy_text: 'B9CBE0', brand: '175CD3', alert: 'B42318', warn: 'B54708', ok: '067647'
  }.freeze
  INVISIBLE = /[\u200d\ufe0e\ufe0f]/
  PRIVATE_USE = /[\u{E000}-\u{F8FF}\u{F0000}-\u{10FFFF}]/

  private

  def palette(name)
    PALETTE.fetch(name)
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
end
