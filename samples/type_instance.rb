class User
  # @type [String]
  attr_accessor :name
  
  # we need to detect when to handle this
  # @type [Array<Integer>]
  attr_accessor :scores
  
  # error: `User.get': no suitable method found to override
  def [] k
    case k
    when "name"
      return @name
    when "scores"
      return @scores
    else
      return nil
    end
  end
end
