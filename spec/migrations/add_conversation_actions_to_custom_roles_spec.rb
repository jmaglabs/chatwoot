# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('db/migrate/20270212100000_add_conversation_actions_to_custom_roles')

RSpec.describe AddConversationActionsToCustomRoles do
  let(:custom_role) { create(:custom_role, permissions: %w[conversation_manage contact_view]) }

  def run_migration(direction)
    ActiveRecord::Migration.suppress_messages { described_class.new.public_send(direction) }
    custom_role.reload.permissions
  end

  it 'keeps the access of the existing roles and gives it back when undone' do
    custom_role

    expect(run_migration(:up)).to match_array(%w[conversation_manage contact_view conversation_reply conversation_assign conversation_update])
    expect(run_migration(:down)).to match_array(%w[conversation_manage contact_view])
  end
end
