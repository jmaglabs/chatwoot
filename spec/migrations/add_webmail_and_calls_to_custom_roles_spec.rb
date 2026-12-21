# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('db/migrate/20270203100000_add_webmail_and_calls_to_custom_roles')

RSpec.describe AddWebmailAndCallsToCustomRoles do
  let(:custom_role) { create(:custom_role, permissions: %w[conversation_manage contact_view]) }

  def run_migration(direction)
    ActiveRecord::Migration.suppress_messages { described_class.new.public_send(direction) }
    custom_role.reload.permissions
  end

  it 'keeps the access of the existing roles and gives it back when undone' do
    custom_role

    expect(run_migration(:up)).to match_array(%w[conversation_manage contact_view webmail_view call_view call_make call_recording])
    expect(run_migration(:down)).to match_array(%w[conversation_manage contact_view])
  end
end
