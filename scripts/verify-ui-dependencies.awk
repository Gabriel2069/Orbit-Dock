# Input: otool -L output for the main executable, including its header.
NR == 1 { next }
NF {
    count++
    path = $1
    if (index(path, "/System/Library/") == 1 || index(path, "/usr/lib/") == 1) next
    if (index(path, "@rpath/") == 1 && substr(path, 8) ~ /^libswift[[:alnum:]_]+[.]dylib$/) next
    print "Unexpected UI dependency:", path
    bad = 1
}
END { exit (bad || count == 0) ? 1 : 0 }
