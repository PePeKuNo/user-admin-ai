class UsersController < ApplicationController
  include UserSelection

  before_action :require_selection, only: :destroy

  def index
    @users = (current_chat&.table_scope || User.all).by_last_seen
    @table_filter = current_chat&.table_filter
  end

  # DELETE /users with user_ids[]: rows are really deleted, sessions go with them.
  def destroy
    count = selected_users.delete_all
    redirect_to users_path, notice: "#{helpers.pluralize(count, "user")} deleted."
  end
end
