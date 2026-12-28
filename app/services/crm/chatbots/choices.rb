# The options of a menu: how each channel shows them and which one the customer
# picked. Buttons and lists are used where the channel has them and the options
# fit; everywhere else the options go numbered in the text.
class Crm::Chatbots::Choices
  MAX = 10
  TITLE_MAX = 24
  # What a menu needs to become buttons or a list: options, letters in a title
  # and letters in the text.
  LIMITS = {
    'Channel::Whatsapp' => { options: 10, title: 24, text: 1024 },
    'Channel::WebWidget' => { options: 10, title: 24, text: 4000 },
    'Channel::Telegram' => { options: 10, title: 24, text: 4000 },
    'Channel::Instagram' => { options: 10, title: 20, text: 4000 },
    'Channel::FacebookPage' => { options: 10, title: 20, text: 640 },
    'Channel::Line' => { options: 4, title: 20, text: 160 }
  }.freeze
  # Instagram only shows the buttons in the app: on a computer the customer reads the numbers.
  BUTTONS_AND_NUMBERS = %w[Channel::Instagram].freeze
  NATIVE_WHATSAPP = %w[whatsapp_cloud default].freeze

  class << self
    # [text, payload] for Crm::Outbound.enqueue.
    def present(text, titles, channel)
      return [numbered(text, titles), {}] unless native?(text, titles, limits(channel))

      text = numbered(text, titles) if BUTTONS_AND_NUMBERS.include?(channel.class.name)
      [text, { 'content_type' => 'input_select', 'items' => titles.map { |title| { 'title' => title, 'value' => title } } }]
    end

    # The option the customer picked, or nil. The last message counts first.
    def pick(options, texts)
      texts.reverse_each do |text|
        option = match(options, Crm::Followups::KeywordClassifier.normalize(text))
        return option if option
      end
      nil
    end

    private

    def limits(channel)
      return if channel.is_a?(Channel::Whatsapp) && NATIVE_WHATSAPP.exclude?(channel.provider)

      LIMITS[channel.class.name]
    end

    def native?(text, titles, limits)
      limits.present? && titles.size <= limits[:options] && text.length <= limits[:text] && titles.all? { |title| title.length <= limits[:title] }
    end

    def numbered(text, titles)
      lines = titles.each.with_index(1).map { |title, number| "#{number}. #{title}" }
      "#{text}\n\n#{lines.join("\n")}"
    end

    # "2", "2.", "opção 2", the title itself or a sentence with one title only.
    def match(options, text)
      return if text.blank?

      titles = options.map { |option| Crm::Followups::KeywordClassifier.normalize(option['title']) }
      index = titles.index(text) || by_number(text, options.size) || by_mention(text, titles)
      options[index] if index
    end

    def by_number(text, size)
      number = text[/\A(?:opcao |option |numero |number )?(\d{1,2})\W*\z/, 1].to_i
      number - 1 if number.between?(1, size)
    end

    def by_mention(text, titles)
      mentioned = titles.each_index.select { |index| titles[index].present? && Crm::Followups::KeywordClassifier.match?(text, titles[index]) }
      mentioned.first if mentioned.one?
    end
  end
end
