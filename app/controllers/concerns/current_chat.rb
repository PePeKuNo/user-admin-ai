module CurrentChat
  extend ActiveSupport::Concern

  included do
    helper_method :current_chat
  end

  private
    def current_chat
      return @current_chat if defined?(@current_chat)

      @current_chat = Current.user.chats.find_by(id: session[:chat_id])
    end

    def current_chat!
      current_chat || (@current_chat = Current.user.chats.create!).tap { |chat| session[:chat_id] = chat.id }
    end
end
