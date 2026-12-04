class ChatsController < ApplicationController
  # DELETE /chat: start a new conversation (the old one stays in the database until the user is deleted).
  def destroy
    session.delete(:chat_id)
    head :no_content
  end
end
