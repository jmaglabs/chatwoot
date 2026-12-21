# One emoji, with its skin tone, joined parts, flag or keycap. Anything else is text, which no channel takes.
module MessageReactions::Emoji
  MAX_LENGTH = 32
  PATTERN = /\p{Extended_Pictographic}|\A[\u{1F1E6}-\u{1F1FF}]{2}\z|\A[0-9#*]\uFE0F?\u20E3\z/
  VARIATION = "\uFE0F".freeze

  def self.valid?(text)
    text = text.to_s
    text.length <= MAX_LENGTH && text.grapheme_clusters.one? && text.match?(PATTERN)
  end

  # Some channels send ❤ and the like without the mark that makes them an emoji, not a black symbol.
  def self.colored(text)
    text&.length == 1 && text.match?(/\P{Emoji_Presentation}/) ? "#{text}#{VARIATION}" : text
  end

  def self.plain(text)
    text.delete(VARIATION)
  end
end
