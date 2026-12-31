# The subject a person files a piece of what the AI knows under (Cérebro). It organizes the screen: no prompt reads it.
module CrmKnowledgeSubject
  extend ActiveSupport::Concern

  SUBJECTS = %w[company products offer sales policies support marketing numbers other].freeze

  included do
    before_validation { self.subject = subject.presence }
    validates :subject, inclusion: { in: SUBJECTS, message: ->(*) { I18n.t('crm_knowledge.errors.subject_invalid') } },
                        allow_nil: true
    around_save :keep_date_when_filed, if: :persisted?
  end

  private

  # Filing is not editing: the AI takes the newest articles first and a proposed new version is compared by date, so
  # changing only the subject keeps the date, and who edited it last. Before the save: ActiveRecord dates the record
  # ahead of the update callbacks.
  def keep_date_when_filed
    return yield unless will_save_change_to_subject? && (changes_to_save.keys - %w[subject updated_by_id]).empty?

    restore_attributes(['updated_by_id']) if has_attribute?(:updated_by_id)
    begin
      self.record_timestamps = false
      yield
    ensure
      self.record_timestamps = true
    end
  end
end
