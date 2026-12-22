# frozen_string_literal: true

require_relative "test_helper"

class DiffParserTest < Minitest::Test
  DIFF = <<~DIFF
    diff --git a/app/models/user.rb b/app/models/user.rb
    index 1111111..2222222 100644
    --- a/app/models/user.rb
    +++ b/app/models/user.rb
    @@ -1,3 +1,3 @@
     class User
    -  def name = first
    +  def name = full
    --- not a header, a deleted line starting with --
     end
    diff --git a/old.rb b/gone.rb
    deleted file mode 100644
    --- a/gone.rb
    +++ /dev/null
    @@ -1 +0,0 @@
    -bye
    diff --git a/a.rb b/b.rb
    similarity index 100%
    rename from a.rb
    rename to b.rb
    diff --git a/logo.png b/logo.png
    Binary files a/logo.png and b/logo.png differ
  DIFF

  def setup = @result = PrScore::DiffParser.parse(DIFF)

  def test_lines_and_signs
    texts = @result.lines.map { [_1.sign, _1.text] }
    assert_includes texts, [:del, "  def name = first"]
    assert_includes texts, [:add, "  def name = full"]
    assert_includes texts, [:del, "-- not a header, a deleted line starting with --"]
    assert_includes texts, [:del, "bye"]
  end

  def test_files_and_metadata
    assert_equal %w[app/models/user.rb gone.rb b.rb logo.png], @result.files
    assert_equal ["b.rb"], @result.renamed_files
    assert_equal ["logo.png"], @result.binary_files
  end

  def test_deleted_file_path
    assert_equal "gone.rb", @result.lines.find { _1.text == "bye" }.file
  end

  def test_hunk_indexes
    assert_equal [0, 1], @result.lines.map(&:hunk).uniq
  end

  # Net::HTTP returns bodies as binary strings.
  def test_binary_string_becomes_utf8
    line = PrScore::DiffParser.parse("diff --git a/a.rb b/a.rb\n@@ -0,0 +1 @@\n+è vero\n".b).lines.first

    assert_equal "è vero", line.text
  end
end
