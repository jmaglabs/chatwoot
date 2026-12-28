# Splits an automated message into bubbles of at most `limit` characters.
#
# It tries paragraphs first, then lines, then sentences, then words, and packs
# the pieces back together greedily so bubbles stay as full as possible. A word
# (or a URL) is never cut: a single word longer than the limit becomes a bubble
# of its own. Without a limit the whole text is one bubble. `max_bytes` is the
# limit of a channel that counts bytes instead of characters.
class Crm::Outbound::BubbleSplitter
  PARAGRAPH_BREAK = /\n[ \t]*\n\s*/
  SENTENCE_BREAK = /(?<=[.!?…])\s+/

  def self.call(text, limit, max_bytes: nil)
    new(text, limit, max_bytes: max_bytes).call
  end

  def initialize(text, limit, max_bytes: nil)
    @text = text.to_s.gsub(/\r\n?/, "\n").strip
    @limit = limit.presence&.to_i
    @max_bytes = max_bytes
  end

  def call
    return [] if @text.blank?
    return [@text] if fits?(@text)

    split_paragraphs
  end

  private

  def split_paragraphs
    paragraphs = pieces(@text, PARAGRAPH_BREAK)
    pack(paragraphs.flat_map { |paragraph| split_lines(paragraph) }, "\n\n")
  end

  def split_lines(paragraph)
    return [paragraph] if fits?(paragraph)

    pack(pieces(paragraph, "\n").flat_map { |line| split_sentences(line) }, "\n")
  end

  def split_sentences(line)
    return [line] if fits?(line)

    pack(pieces(line, SENTENCE_BREAK).flat_map { |sentence| split_words(sentence) }, ' ')
  end

  def split_words(sentence)
    return [sentence] if fits?(sentence)

    pack(sentence.split(/\s+/), ' ')
  end

  def pieces(text, separator)
    text.split(separator).map(&:strip).compact_blank
  end

  def fits?(text)
    (@limit.nil? || text.length <= @limit) && (@max_bytes.nil? || text.bytesize <= @max_bytes)
  end

  # Joins consecutive pieces with `separator` while the result still fits.
  def pack(pieces, separator)
    pieces.each_with_object([]) do |piece, bubbles|
      if bubbles.any? && fits?(bubbles.last + separator + piece)
        bubbles[-1] = bubbles.last + separator + piece
      else
        bubbles << piece
      end
    end
  end
end
