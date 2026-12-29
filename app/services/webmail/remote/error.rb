# A problem the person reading the provider's folders can understand. The key
# is a text of webmail.errors; the provider's own message can hold addresses
# and never reaches the browser.
class Webmail::Remote::Error < StandardError
  attr_reader :key

  def initialize(key)
    @key = key
    super(I18n.t("webmail.errors.#{key}"))
  end
end
