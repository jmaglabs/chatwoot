# Title and body of a notice in the current locale. Meta's codes (reason, quality, category...)
# are translated here; a code without a translation is shown as Meta sent it.
class Whatsapp::AccountEvents::NoticeText
  SCOPE = 'whatsapp_account_notices'.freeze
  TRANSLATED = { 'from_quality' => 'qualities', 'to_quality' => 'qualities', 'from_category' => 'categories', 'to_category' => 'categories' }.freeze
  COMPUTED = %w[restrictions reason expires_at limit previous_limit].freeze

  def initialize(kind, data)
    @kind = kind.to_s
    @data = data.to_h.stringify_keys
  end

  def title
    I18n.t("#{SCOPE}.kinds.#{@kind}.title", **values)
  end

  def body
    [I18n.t("#{SCOPE}.kinds.#{@kind}.body", **values), reason, expiration].compact_blank.join(' ')
  end

  private

  def values
    @values ||= @data.except(*COMPUTED).to_h { |key, value| [key.to_sym, translate(TRANSLATED[key], value)] }
                     .merge(restrictions: restrictions, limit: limit, before: previous_limit)
  end

  def translate(group, code)
    return code if group.nil?

    I18n.t("#{SCOPE}.#{group}.#{code}", default: humanize(code))
  end

  def restrictions
    codes = Array(@data['restrictions'])
    return I18n.t("#{SCOPE}.restrictions.unknown") if codes.empty?

    codes.map { |code| translate('restrictions', code) }.join('; ')
  end

  def limit
    value = @data['limit']
    return I18n.t("#{SCOPE}.unlimited") if value == 'unlimited'

    I18n.t("#{SCOPE}.up_to", limit: delimited(value))
  end

  def previous_limit
    value = @data['previous_limit']
    return '' if value.blank?

    I18n.t("#{SCOPE}.before", limit: value == 'unlimited' ? I18n.t("#{SCOPE}.no_limit") : delimited(value))
  end

  def delimited(number)
    ActiveSupport::NumberHelper.number_to_delimited(number, delimiter: I18n.t("#{SCOPE}.delimiter"))
  end

  def reason
    code = @data['reason'].to_s
    return if code.blank? || code == 'NONE'

    I18n.t("#{SCOPE}.reason", reason: translate('reasons', code))
  end

  def expiration
    time = Time.zone.parse(@data['expires_at'].to_s)
    I18n.t("#{SCOPE}.expires", date: time.strftime(I18n.t("#{SCOPE}.date_format"))) if time
  rescue ArgumentError
    nil
  end

  def humanize(code)
    code.to_s.tr('_', ' ').downcase
  end
end
