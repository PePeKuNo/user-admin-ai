class Users::BlocksController < ApplicationController
  include UserSelection

  before_action :require_selection

  # POST /users/block
  def create
    count = selected_users.update_all(status: "blocked", updated_at: Time.current)
    redirect_to users_path, notice: "#{helpers.pluralize(count, "user")} blocked."
  end

  # DELETE /users/block
  def destroy
    count = selected_users.update_all(status: "active", updated_at: Time.current)
    redirect_to users_path, notice: "#{helpers.pluralize(count, "user")} unblocked."
  end
end
