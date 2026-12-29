# An account may use more than one Google login, each with its own profiles. The logins,
# profiles and reviews that are there stay as they are.
class AllowManyGoogleBusinessLogins < ActiveRecord::Migration[7.1]
  def up
    change_table :google_business_connections, bulk: true do |t|
      t.string :google_account_name
      t.string :google_account_title
    end
    replace_account_index(unique: false)

    # What 'Desconectar' left behind: no login and no profile. Now the row goes away with the login.
    logins.where(refresh_token: nil).where.not(id: table(:google_business_profiles).select(:google_business_connection_id)).delete_all
  end

  def down
    many = logins.group(:account_id).having('COUNT(*) > 1').pluck(:account_id)
    if many.any?
      raise ActiveRecord::IrreversibleMigration,
            "Accounts with more than one Google Business login: #{many.join(', ')}. Leave one login in each before going back."
    end

    replace_account_index(unique: true)
    change_table :google_business_connections, bulk: true do |t|
      t.remove :google_account_name, :google_account_title
    end
  end

  private

  def logins
    table(:google_business_connections)
  end

  # The rows as they are, whatever the models become.
  def table(name)
    Class.new(ActiveRecord::Base) { self.table_name = name }
  end

  def replace_account_index(unique:)
    remove_index :google_business_connections, :account_id
    add_index :google_business_connections, :account_id, unique: unique
  end
end
