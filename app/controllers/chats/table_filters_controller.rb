class Chats::TableFiltersController < ApplicationController
  # DELETE /chat/table_filter: show all users again.
  def destroy
    current_chat&.update!(table_filter: nil)
    redirect_to users_path, notice: "Filter removed.", status: :see_other
  end
end
