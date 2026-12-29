# Emails come in any encoding, sometimes broken; the answer has to be UTF-8.
module Webmail::Remote::Text
  module_function

  def clean(value)
    case value
    when String then clean_string(value)
    when Hash then value.transform_values { |item| clean(item) }
    when Array then value.map { |item| clean(item) }
    else value
    end
  end

  def clean_string(text)
    text = text.dup.force_encoding(Encoding::UTF_8) if text.encoding == Encoding::BINARY
    text.encode(Encoding::UTF_8, invalid: :replace, undef: :replace).scrub.delete("\u0000")
  end
end
