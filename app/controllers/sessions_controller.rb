class SessionsController < ApplicationController
  allow_unauthenticated_access only: %i[ new create ]
  rate_limit to: 10, within: 3.minutes, only: :create, with: -> { redirect_to new_session_path, alert: "Too many attempts. Try again in a few minutes." }

  def new
  end

  def create
    user = User.authenticate_by(params.permit(:email_address, :password))

    if user.nil?
      redirect_to new_session_path(email_address: params[:email_address]), alert: "Invalid email or password."
    elsif user.blocked?
      redirect_to new_session_path(email_address: params[:email_address]), alert: "Your account is blocked."
    else
      start_new_session_for user
      redirect_to after_authentication_url, notice: "Signed in as #{user.name}."
    end
  end

  def destroy
    terminate_session
    redirect_to new_session_path, notice: "You have been signed out.", status: :see_other
  end
end
