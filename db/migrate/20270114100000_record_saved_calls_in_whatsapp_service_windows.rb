# A customer who called before release #300 had the window closed here and open at Meta.
class RecordSavedCallsInWhatsappServiceWindows < ActiveRecord::Migration[7.1]
  disable_ddl_transaction!

  def up
    Whatsapp::ServiceWindow::SavedCalls.new.perform
  end

  def down; end
end
