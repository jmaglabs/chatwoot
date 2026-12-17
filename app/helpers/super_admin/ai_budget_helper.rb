# Super Admin > account > IA: the CRM AI budget is in BRL cents; the page shows
# it in reais with the separators of the installation language.
module SuperAdmin::AiBudgetHelper
  def ai_budget_money(cents)
    number_to_currency(cents.to_d / 100, unit: 'R$', format: '%u %n', **ai_budget_separators)
  end

  # Value of the budget field: "150,00" (pt) or "150.00" (en); blank without a budget.
  def ai_budget_input(cents)
    return '' if cents.blank?

    format('%.2f', cents.to_d / 100).tr('.', ai_budget_separators[:separator])
  end

  # Last saved change of the budget or the alert, or nil.
  def ai_budget_last_change(setting)
    return unless setting.persisted?

    setting.audits.reorder(created_at: :desc, id: :desc).first
  end

  private

  def ai_budget_separators
    I18n.locale.to_s.start_with?('pt') ? { separator: ',', delimiter: '.' } : { separator: '.', delimiter: ',' }
  end
end
