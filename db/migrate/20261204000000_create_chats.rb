class CreateChats < ActiveRecord::Migration[8.1]
  def change
    create_table :chats do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.jsonb :messages, null: false, default: []
      t.jsonb :table_filter

      t.timestamps
    end
  end
end
