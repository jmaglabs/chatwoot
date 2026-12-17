# Funnel, stage, inbox and assignee move from the lead source ("Fonte de
# captação") to the lead rules ("Regras de lead"). Additive only: the old
# columns of crm_lead_sources stay (no data is deleted) but are no longer read.
#
# Each source that had a funnel gets an equivalent rule, turned on and named
# after the source, so it keeps creating the same cards.
# rubocop:disable Style/OneClassPerFile
class MoveLeadSourceActionsToRules < ActiveRecord::Migration[8.0]
  # Plain models, so later changes to the app models cannot break this file.
  class LeadSource < ApplicationRecord
    self.table_name = 'crm_lead_sources'
  end

  class LeadRule < ApplicationRecord
    self.table_name = 'crm_lead_rules'
  end

  RULE_NAME_LIMIT = 120

  def up
    add_column :crm_lead_rules, :any_lead_source, :boolean, null: false, default: false
    add_reference :crm_lead_rules, :target_inbox, foreign_key: { to_table: :inboxes, on_delete: :nullify }
    add_reference :crm_lead_rules, :assignee, foreign_key: { to_table: :users, on_delete: :nullify }
    add_reference :crm_lead_sources, :converted_rule, foreign_key: { to_table: :crm_lead_rules, on_delete: :nullify }

    # A source no longer depends on a funnel: deleting the funnel keeps it.
    change_column_null :crm_lead_sources, :funnel_id, true
    remove_foreign_key :crm_lead_sources, :crm_funnels, column: :funnel_id
    add_foreign_key :crm_lead_sources, :crm_funnels, column: :funnel_id, on_delete: :nullify

    LeadSource.reset_column_information
    LeadRule.reset_column_information
    convert_sources
  end

  # The rules created by `up` stay after a rollback (they may have been edited
  # since). Turn them off by hand before rolling back, or a source that still has
  # its old funnel and its converted rule can create two cards for one lead.
  def down
    remove_foreign_key :crm_lead_sources, :crm_funnels, column: :funnel_id
    add_foreign_key :crm_lead_sources, :crm_funnels, column: :funnel_id, on_delete: :cascade
    change_column_null :crm_lead_sources, :funnel_id, false unless LeadSource.exists?(funnel_id: nil)

    remove_reference :crm_lead_sources, :converted_rule, foreign_key: { to_table: :crm_lead_rules }
    remove_reference :crm_lead_rules, :assignee, foreign_key: { to_table: :users }
    remove_reference :crm_lead_rules, :target_inbox, foreign_key: { to_table: :inboxes }
    remove_column :crm_lead_rules, :any_lead_source
  end

  private

  def convert_sources
    LeadSource.where.not(funnel_id: nil).where(converted_rule_id: nil).order(:id).find_each do |source|
      now = Time.current
      rule = LeadRule.create!(
        account_id: source.account_id, name: rule_name(source), active: true, condition_type: 'lead_source',
        lead_source_id: source.id, funnel_id: source.funnel_id, stage_id: source.stage_id,
        target_inbox_id: source.inbox_id, assignee_id: source.default_assignee_id, created_at: now, updated_at: now
      )
      source.update_columns(converted_rule_id: rule.id) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  # Rule names are unique per account (case-insensitive).
  def rule_name(source)
    base = source.name.to_s.squish.presence || "Fonte #{source.id}"
    candidates = [base, with_suffix(base, ' (fonte)'), with_suffix(base, " (fonte #{source.id})")]
    candidates.find { |name| !name_taken?(source.account_id, name) } || with_suffix(base, " (#{SecureRandom.hex(4)})")
  end

  def with_suffix(base, suffix)
    base.first(RULE_NAME_LIMIT - suffix.length) + suffix
  end

  def name_taken?(account_id, name)
    LeadRule.where(account_id: account_id).exists?(['lower(name) = ?', name.first(RULE_NAME_LIMIT).downcase])
  end
end
# rubocop:enable Style/OneClassPerFile
