class CreateCrmContactOwners < ActiveRecord::Migration[8.0]
  # The seller who owns a contact (one per contact). Shown in the contact panel
  # and on the Atendimento page; admins set it. Gone with the contact, the
  # account or the person.
  def change
    create_table :crm_contact_owners do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :contact, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.references :user, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :assigned_by, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
      t.timestamps

      t.index [:account_id, :user_id], name: 'index_crm_contact_owners_on_account_and_user'
    end
  end
end
