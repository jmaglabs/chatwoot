# Checks of the `classify_reply` step, part of Crm::Followups::StepsValidator.
module Crm::Followups::ClassifyReplyValidation
  CLASSIFY_MODES = %w[keywords ai].freeze
  CATEGORY_KEY_FORMAT = /\A[a-z0-9_]{1,30}\z/
  MAX_CATEGORIES = 10
  MAX_KEYWORDS = 30
  KEYWORD_MAX = 60
  CATEGORY_LABEL_MAX = 60

  private

  def validate_classify_reply(step)
    id = step['id']
    mode = step['mode'].to_s
    add(id, :mode_invalid) unless CLASSIFY_MODES.include?(mode)
    validate_duration(id, step['wait_up_to'])
    keys = validate_categories(id, step['categories'], keywords_required: mode == 'keywords')
    validate_reply_branches(id, step['branches'], keys)
  end

  def validate_categories(id, categories, keywords_required:)
    return add(id, :categories_blank) && [] unless categories.is_a?(Array) && categories.any?

    add(id, :too_many_categories, max: MAX_CATEGORIES) if categories.size > MAX_CATEGORIES
    keys = []
    categories.each do |category|
      next add(id, :category_invalid) unless category.is_a?(Hash)

      validate_category_key(id, category['key'].to_s, keys)
      validate_category_label(id, category['label'])
      validate_keywords(id, category, keywords_required)
    end
    keys
  end

  def validate_category_key(id, key, keys)
    if !key.match?(CATEGORY_KEY_FORMAT) || Crm::Followups::StepTree::FIXED_REPLY_BRANCHES.include?(key)
      add(id, :category_key_invalid)
    elsif keys.include?(key)
      add(id, :category_key_duplicated, key: key)
    end
    keys << key
  end

  def validate_category_label(id, label)
    add(id, :category_label_blank, max: CATEGORY_LABEL_MAX) unless text?(label, CATEGORY_LABEL_MAX)
  end

  def validate_keywords(id, category, keywords_required)
    keywords = category.fetch('keywords', nil) || []
    return add(id, :keywords_invalid, max: KEYWORD_MAX) unless keywords.is_a?(Array)
    return add(id, :keywords_blank, label: category['label']) if keywords_required && keywords.empty?

    validate_keyword_list(id, keywords)
  end

  def validate_keyword_list(id, keywords)
    return add(id, :too_many_keywords, max: MAX_KEYWORDS) if keywords.size > MAX_KEYWORDS

    add(id, :keywords_invalid, max: KEYWORD_MAX) unless keywords.all? { |keyword| text?(keyword, KEYWORD_MAX) }
  end

  def validate_reply_branches(id, branches, keys)
    return add(id, :reply_branches_invalid) unless branches.is_a?(Hash)

    allowed = keys + Crm::Followups::StepTree::FIXED_REPLY_BRANCHES
    branches.each do |key, sequence|
      add(id, :reply_branch_unknown, key: key) unless allowed.include?(key.to_s)
      add(id, :reply_branches_invalid) unless sequence.is_a?(Array)
    end
  end
end
