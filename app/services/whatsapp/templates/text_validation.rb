# Header, body and footer rules of Whatsapp::Templates::FormBuilder (JMAG Labs fork).
# Meta limits: header 60 characters with 1 variable, body 1024, footer 60 without variables.
module Whatsapp::Templates::TextValidation
  include Whatsapp::Templates::MetaRules

  POSITIONAL_NAME = /\A[1-9]\d*\z/

  private

  def validate_header
    add('header.format', 'header_format') unless HEADER_FORMATS.include?(header_format)
    if header_format == 'TEXT'
      examples = [header['example'].to_s.strip]
      validate_text_with_variables('header.text', header['text'], LIMITS[:header_text], examples: examples, max_variables: 1)
    elsif media_header? && @header_handle.blank?
      add('header.sample', 'header_sample_required')
    end
  end

  def validate_body
    text = body['text'].to_s.strip
    return add('body.text', 'edge_variables') if text.match?(EDGE_VARIABLE)

    validate_text_with_variables('body.text', text, LIMITS[:body], examples: body_examples)
  end

  def validate_footer
    text = footer['text'].to_s.strip
    add('footer.text', 'too_long', count: LIMITS[:footer]) if text.length > LIMITS[:footer]
    add('footer.text', 'footer_variables') if text.match?(VARIABLE)
  end

  # Positional variables numbered from 1 without gaps, never side by side, each with a sample.
  def validate_text_with_variables(field, value, limit, examples:, max_variables: nil)
    text = value.to_s.strip
    return add(field, 'required') if text.blank?
    return add(field, 'too_long', count: limit) if text.length > limit

    count = validate_variables(field, text, max_variables)
    validate_samples(field, examples, count) if count&.positive?
  end

  # Returns how many variables the text has, or nil after adding an error.
  def validate_variables(field, text, max_variables)
    names = variables(text)
    return 0 if names.empty?
    return add(field, 'variable_format') unless names.all? { |name| name.match?(POSITIONAL_NAME) }

    numbers = names.map(&:to_i).uniq.sort
    return add(field, 'variable_order', count: numbers.size) unless numbers == (1..numbers.size).to_a

    numbers.size if variable_layout_ok?(field, text, numbers.size, max_variables)
  end

  def variable_layout_ok?(field, text, count, max_variables)
    if max_variables && count > max_variables
      add(field, 'too_many_variables', count: max_variables)
    elsif text.match?(ADJACENT_VARIABLES)
      add(field, 'adjacent_variables')
    else
      return true
    end
    false
  end

  def validate_samples(field, examples, count)
    samples = examples.first(count)
    return add(field.sub(/\.text\z/, '.examples'), 'samples_required') if samples.size < count || samples.any?(&:blank?)

    add(field.sub(/\.text\z/, '.examples'), 'too_long', count: LIMITS[:sample]) if samples.any? { |sample| sample.length > LIMITS[:sample] }
  end
end
