# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('db/migrate/20270311100000_allow_many_google_business_logins')

RSpec.describe AllowManyGoogleBusinessLogins do
  def migrate(direction)
    ActiveRecord::Migration.suppress_messages { described_class.migrate(direction) }
    GoogleBusinessConnection.reset_column_information
  end

  def everything
    [GoogleBusinessConnection, GoogleBusinessProfile, GoogleBusinessReview, GoogleBusinessReviewSuggestion].map do |model|
      model.order(:id).map { |record| record.attributes.except('google_account_name', 'google_account_title') }
    end
  end

  def one_login_per_account?
    ActiveRecord::Base.connection.indexes(:google_business_connections).find { |index| index.columns == ['account_id'] }.unique
  end

  # Other specs in this process use the new columns.
  after { GoogleBusinessConnection.reset_column_information }

  it 'goes back and forward without losing the login, its profiles or their reviews' do
    connection = create(:google_business_connection, :connected, connected_by: create(:user))
    profile = create(:google_business_profile, google_business_connection: connection, ai_mode: 'suggest', ai_instructions: 'Texto fictício')
    create(:google_business_review_suggestion, google_business_review: create(:google_business_review, google_business_profile: profile))
    before = everything

    migrate(:down)
    expect(one_login_per_account?).to be(true)
    expect(everything).to eq(before)

    migrate(:up)
    expect(one_login_per_account?).to be(false)
    expect(everything).to eq(before)
    expect(GoogleBusinessConnection.sole).to have_attributes(refresh_token: 'fake-refresh-token', ready?: true, google_account_name: nil)
  end

  it 'clears only the rows without login and without profile' do
    migrate(:down)
    fallen = create(:google_business_connection, token_status: 'missing')
    create(:google_business_profile, google_business_connection: fallen)
    create(:google_business_connection)

    migrate(:up)

    expect(GoogleBusinessConnection.all).to eq([fallen])
  end

  it 'does not go back while an account has two logins, and deletes none' do
    connection = create(:google_business_connection, :connected)
    create(:google_business_connection, :connected, account: connection.account)

    expect { migrate(:down) }.to raise_error(StandardError, /more than one Google Business login: #{connection.account_id}/)
    expect(GoogleBusinessConnection.count).to eq(2)
  end
end
