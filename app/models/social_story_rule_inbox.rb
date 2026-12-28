# A network where a rule posts its stories.
class SocialStoryRuleInbox < ApplicationRecord
  belongs_to :rule, class_name: 'SocialStoryRule', inverse_of: :rule_inboxes
  belongs_to :inbox
end
