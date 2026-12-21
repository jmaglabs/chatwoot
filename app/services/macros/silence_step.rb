# The "wait for silence" step of a macro: `action_params` is the amount and the
# unit, both as text (["2", "hours"]). The steps after it only run when the
# customer sends nothing for that long.
module Macros::SilenceStep
  NAME = 'wait_for_silence'.freeze
  UNITS = { 'minutes' => 1.minute, 'hours' => 1.hour, 'days' => 1.day }.freeze
  MIN = 1.minute
  MAX = 90.days

  module_function

  def wait?(action)
    action.is_a?(Hash) && (action['action_name'] || action[:action_name]).to_s == NAME
  end

  # Nil when the amount or the unit is not valid.
  def duration(action)
    amount, unit = params(action)
    return unless amount.to_s.match?(/\A\d{1,6}\z/) && UNITS.key?(unit)

    value = amount.to_i * UNITS[unit]
    value if value.between?(MIN, MAX)
  end

  # "2 hours", in the current locale.
  def label(action)
    amount, unit = params(action)
    I18n.t("macros.silence.duration.#{unit}", count: amount.to_i)
  end

  def params(action)
    Array(action['action_params'] || action[:action_params])
  end
end
