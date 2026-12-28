# One time of a rule of automatic stories, and what came of it: a publication, or why there was none.
class SocialStorySlot < ApplicationRecord
  ERRORS = %w[late no_file collection_empty refused].freeze

  belongs_to :rule, class_name: 'SocialStoryRule', inverse_of: :slots
  belongs_to :publication, class_name: 'SocialPublication', optional: true
end
