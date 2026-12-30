class Letcad < Formula
  desc "Live editor for CAD models written in Swift"
  homepage "https://github.com/letCAD/Studio"
  # from git and not the tag's archive, as Studio asks git for its version
  url "https://github.com/letCAD/Studio.git",
      tag:      "0.2.0",
      revision: "ce0815d7bec9feb884f5a33c8250b247886c0e13"
  license "MIT"
  head "https://github.com/letCAD/Studio.git", branch: "main"

  depends_on arch: :arm64  # OpenCascade is built for these Macs only
  depends_on :macos

  # nothing here is a library for other formulae, and projects find Studio's own as after `make install`
  preserve_rpath

  def install
    # not `depends_on xcode:`, which refuses a Mac that only has the command line tools
    swift = Utils.safe_popen_read("swift", "--version")[/Swift version (\d+\.\d+)/, 1]
    if swift.nil? || Version.new(swift) < Version.new("6.2")
      odie "Studio needs Swift 6.2 or later, and this Mac has #{swift || "none"}. " \
           "Update Xcode or its command line tools to version 26 or later."
    end

    # Projects are compiled against these sources, so they stay installed, and are built where they stay. git tells
    # Studio its version, for the examples it downloads ready to open
    libexec.install Dir["*"], ".git", ".gitignore"
    cd libexec do
      # Homebrew has its own sandbox, and Swift's can't run inside it: also for what `prepare` and `make` build
      ENV["STUDIO_SWIFT_FLAGS"] = "--disable-sandbox"
      system "swift", "build", "--disable-sandbox", *std_swift_args, "--product", "c2c"
      # OpenCascade and the viewer, once for all projects
      system "swift", "build", "--disable-sandbox", *std_swift_args, "--product", "StudioLibrary"
      system ".build/release/c2c", "prepare"
      system "make", "launcher", "APPLICATIONS=#{prefix}"
    end
    bin.install_symlink libexec/".build/release/c2c" => "letcad"
    bin.install_symlink libexec/".build/release/c2c"
  end

  def caveats
    <<~EOS
      To have the letCAD Studio app in your Applications folder:
        mkdir -p ~/Applications && ln -sfn "#{opt_prefix}/letCAD Studio.app" ~/Applications/
    EOS
  end

  test do
    assert_match "letcad build", shell_output("#{bin}/letcad help")
  end
end
