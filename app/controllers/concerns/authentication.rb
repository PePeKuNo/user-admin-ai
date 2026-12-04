module Authentication
  extend ActiveSupport::Concern

  included do
    before_action :require_authentication
    helper_method :authenticated?
  end

  class_methods do
    def allow_unauthenticated_access(**options)
      skip_before_action :require_authentication, **options
    end
  end

  private
    def authenticated?
      resume_session
    end

    # Runs before every request except login and registration. The session is
    # loaded from the database each time, so a deleted user (whose sessions are
    # removed by the foreign key cascade) or a blocked user is sent to the login page.
    def require_authentication
      return request_authentication unless resume_session
      return reject_blocked_user if Current.user.blocked?

      Current.user.mark_seen
    end

    def resume_session
      Current.session ||= find_session_by_cookie
    end

    def find_session_by_cookie
      Session.find_by(id: cookies.signed[:session_id]) if cookies.signed[:session_id]
    end

    def request_authentication
      alert = "Your session has ended. Please sign in again." if cookies.signed[:session_id]
      cookies.delete(:session_id)
      session[:return_to_after_authenticating] = request.url if request.get? && !request.format.json?
      redirect_to_login alert
    end

    def reject_blocked_user
      terminate_session
      redirect_to_login "Your account is blocked."
    end

    # JSON requests (the AI chat) get the login URL back and the page navigates there itself.
    def redirect_to_login(alert)
      if request.format.json?
        flash[:alert] = alert if alert
        render json: { redirect_to: new_session_path }, status: :unauthorized
      else
        redirect_to new_session_path, alert: alert
      end
    end

    def after_authentication_url
      session.delete(:return_to_after_authenticating) || root_url
    end

    def start_new_session_for(user)
      user.mark_seen(force: true)
      user.sessions.create!(user_agent: request.user_agent, ip_address: request.remote_ip).tap do |session|
        Current.session = session
        cookies.signed.permanent[:session_id] = { value: session.id, httponly: true, same_site: :lax }
      end
    end

    def terminate_session
      Current.session.destroy
      cookies.delete(:session_id)
    end
end
