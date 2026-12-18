module Api::V1::DataExportsHelper
  def retryable_export_ids(exports)
    candidates = exports.select { |export| export.retryable? && policy(export).retry? }
    memberships = Current.account.account_users.where(user_id: candidates.map(&:initiated_by_id))
    by_user = memberships.index_by(&:user_id)
    candidates.filter_map { |export| export.id if export.requester_authorized?(by_user[export.initiated_by_id]) }
  end

  def public_export_options(export)
    options = export.export_options
    # The marked contacts can be thousands of ids: the screen only needs how many.
    return options.except('contact_ids').merge('contacts_count' => options['contact_ids'].size) if options.key?('contact_ids')
    return options unless export.data_type == 'conversations'

    # Rails drops nulls inside arrays on input. Return the same unset choice the API accepts.
    filters = options.fetch('filters').transform_values do |value|
      next value unless value.is_a?(Array)

      value.map { |choice| choice.nil? ? 'none' : choice }
    end
    options.slice('columns', 'include_message_history').merge('filters' => filters)
  end
end
