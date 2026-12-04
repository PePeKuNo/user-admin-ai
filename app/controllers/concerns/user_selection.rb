module UserSelection
  extend ActiveSupport::Concern

  private
    def selected_user_ids
      Array(params[:user_ids]).compact_blank
    end

    def selected_users
      User.where(id: selected_user_ids)
    end

    def require_selection
      redirect_to users_path, alert: "Select at least one user." if selected_user_ids.empty?
    end
end
