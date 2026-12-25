# @namespace Ruby
class CSVWriter < GLib::Object
  # @param col_sep [String]
  def initialize(col_sep = ",")
    # @type [String]
    @_col_sep = col_sep
    # @type [Array<String>]
    @_lines = []
  end

  # @param row [Array<String>]
  # @return [CSVWriter]
  def <<(row)
    @_lines << CSV.generate_line(row, @_col_sep)
    return self
  end

  # @param row [Array<String>]
  # @return [void]
  def puts(row)
    @_lines << CSV.generate_line(row, @_col_sep)
  end

  # @return [String]
  def to_s
    return @_lines.join("")
  end
end

# @namespace Ruby
class CSV < GLib::Object
  # @param str [String]
  # @param col_sep [String]
  # @return [Array<Array<String>>]
  def self.parse(str, col_sep = ",")
    # @type [Array<Array<String>>]
    rows = []
    # @type [Array<String>]
    cur_row = []
    field = ""
    in_quotes = false
    i = 0
    len = str.length

    while i < len
      ch = str[i, 1]
      if in_quotes
        if ch == "\""
          if (i + 1) < len && str[i + 1, 1] == "\""
            field = field + "\""
            i += 2
            next
          else
            in_quotes = false
            i += 1
            next
          end
        else
          field = field + ch
          i += 1
          next
        end
      else
        if ch == "\""
          in_quotes = true
          i += 1
          next
        elsif ch == col_sep
          cur_row << field
          field = ""
          i += 1
          next
        elsif ch == "\r"
          cur_row << field
          rows << cur_row
          # @type [Array<String>]
          cur_row = []
          field = ""
          if (i + 1) < len && str[i + 1, 1] == "\n"
            i += 2
          else
            i += 1
          end
          next
        elsif ch == "\n"
          cur_row << field
          rows << cur_row
          # @type [Array<String>]
          cur_row = []
          field = ""
          i += 1
          next
        else
          field = field + ch
          i += 1
          next
        end
      end
    end

    if field.length > 0 || cur_row.length > 0
      cur_row << field
      rows << cur_row
    end

    return rows
  end

  # @param line [String]
  # @param col_sep [String]
  # @return [Array<String>]
  def self.parse_line(line, col_sep = ",")
    rows = parse(line, col_sep)
    return rows.length > 0 ? rows[0] : []
  end

  # @param row [Array<String>]
  # @param col_sep [String]
  # @return [String]
  def self.generate_line(row, col_sep = ",")
    # @type [Array<String>]
    escaped = []
    i = 0
    while i < row.length
      cell = row[i]
      needs_quote = cell.include?(col_sep) || cell.include?("\"") || cell.include?("\n") || cell.include?("\r")
      if needs_quote
        escaped << "\"" + cell.gsub("\"", "\"\"") + "\""
      else
        escaped << cell
      end
      i += 1
    end
    return escaped.join(col_sep) + "\n"
  end

  # @param col_sep [String]
  # @yield [CSVWriter]
  # @return [String]
  def self.generate(col_sep = ",", &block)
    writer = CSVWriter.new(col_sep)
    block.call(writer) if block != nil
    return writer.to_s
  end

  # @param path [String]
  # @param col_sep [String]
  # @return [Array<Array<String>>]
  def self.read(path, col_sep = ",")
    content = ""
    GLib::FileUtils.get_contents(path, content)
    return parse(content, col_sep)
  end

  # @param path [String]
  # @param col_sep [String]
  # @yield [Array<String>]
  # @return [void]
  def self.foreach(path, col_sep = ",", &block)
    rows = read(path, col_sep)
    i = 0
    while i < rows.length
      block.call(rows[i]) if block != nil
      i += 1
    end
  end
end
