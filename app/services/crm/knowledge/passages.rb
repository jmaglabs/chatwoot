# Which parts of the articles go in a prompt that has no room for all of them (Crm::Ai::Context,
# Crm::Ai::KnowledgeAutoSave). A short article is one unit, whole or out. A long one is read in passages:
# its size never leaves it out, and it takes the room of the passages chosen only. A question stays with its answer.
#
#   Crm::Knowledge::Passages.pick(items, words: words_of(question), limit: 8_000, words_of: method(:words_of))
#
# returns, best first, whole articles and, of the long ones, an Excerpt (id, title, content) with what was chosen.
module Crm::Knowledge::Passages
  # An article up to this size goes whole or not at all.
  WHOLE = 4_000
  PASSAGE = 1_500
  GAP = "\n[...]\n".freeze
  # "### " and the blank line that come with each title.
  HEAD = 6
  QUESTION = /\A\s*(?:[-*•]\s*)?(?:\d+[.)]\s*)?(?:pergunta|question|p|q)\s*\d*\s*:/i
  HEADING = /\A\s*\#{1,6}\s/
  # Where a paragraph may end a block. A question mark is not one: the answer comes next.
  SENTENCE_END = /[.!;:)"'”]\z/

  # position nil: the whole article.
  Unit = Struct.new(:item, :order, :position, :text)
  Excerpt = Struct.new(:id, :title, :content)

  module_function

  # items: in the order that breaks ties. words_of: gives the words of a text.
  def pick(items, words:, limit:, words_of:)
    units = items.each_with_index.flat_map { |item, order| units_of(item, order) }
    # Among equals, the start of every article goes before the rest of a long one.
    ranked = units.sort_by { |unit| [-score(unit, words, words_of), unit.position.to_i, unit.order] }
    fill(ranked, limit).group_by(&:item).map { |item, chosen| article(item, chosen) }
  end

  def split(content)
    pack(blocks(content).flat_map { |block| block.strip.length > WHOLE ? cut(block) : [block.strip] }.reject(&:empty?))
  end

  def units_of(item, order)
    return [Unit.new(item, order, nil, item.content)] if item.content.length <= WHOLE

    split(item.content).each_with_index.map { |text, position| Unit.new(item, order, position, text) }
  end

  # Words of the title count double. A later passage with none of the words does not get them from the title
  # alone, or one long article would fill the prompt just by its name.
  def score(unit, words, words_of)
    return 0 if words.empty?

    found = words_of.call(unit.text)
    hits = words.count { |word| found.include?(word) }
    return hits if unit.position.to_i.positive? && hits.zero?

    title = words_of.call(unit.item.title)
    hits + (2 * words.count { |word| title.include?(word) })
  end

  def fill(units, limit)
    used = 0
    started = Set.new
    units.select do |unit|
      cost = unit.text.length + (started.include?(unit.item) ? GAP.length : unit.item.title.length + HEAD)
      next false if used + cost > limit

      used += cost
      started << unit.item
    end
  end

  def article(item, chosen)
    return item if chosen.first.position.nil?

    runs = chosen.sort_by(&:position).slice_when { |before, after| after.position != before.position + 1 }
    Excerpt.new(item.id, item.title, runs.map { |run| run.map(&:text).join("\n\n") }.join(GAP))
  end

  # A file with marked questions breaks only at them (and at headings); other texts, at the end of a paragraph.
  def blocks(content)
    lines = content.lines
    marked = lines.many? { |line| line.match?(QUESTION) }
    lines.each_with_object([]) do |line, list|
      if list.empty? || new_block?(line, list.last, marked)
        list << line.dup
      else
        list.last << line
      end
    end
  end

  # A blank line in the middle of a sentence (text of a PDF) does not break it.
  def new_block?(line, block, marked)
    return true if line.match?(HEADING)
    return line.match?(QUESTION) if marked

    line.present? && block.match?(/\n[ \t\r]*\n\z/) && block.rstrip.match?(SENTENCE_END)
  end

  # A block too long for one piece, at line ends. Each piece of an answer keeps its question.
  def cut(block)
    first = block.strip.lines.first.strip
    question = first if first.length <= 300 && (first.end_with?('?') || first.match?(QUESTION))
    lines = Crm::Knowledge::TopicLines.new(block.strip)
    pieces = lines.pieces(0, lines.size, PASSAGE)
    return pieces unless question

    pieces.map.with_index { |piece, index| index.zero? ? piece : "#{question}#{GAP}#{piece}" }
  end

  def pack(blocks)
    blocks.each_with_object([]) do |block, list|
      if list.any? && list.last.length + block.length + 2 <= PASSAGE
        list[-1] = "#{list.last}\n\n#{block}"
      else
        list << block
      end
    end
  end
end
