```
Usage: uploader.sh [OPTION]... FILE(s)...

Upload files & copy links to the clipboard
For archives, password is copied as the last line

Options:
  -s, --services LIST
      Services to upload separated by commas.
      More then one: Uploaded in parallel
      A service is skipped and reported as failed or
	  if the file is over the limit
      Default: tmp0

        tmp0      https://tmp0.cc       max 2 GB, kept for 30 days
        temp      https://temp.sh       max 4 GB, kept for 3 days
        filebin   https://filebin.net   no size limit, kept for 6 days
                                        anyone with the link can add or
                                        delete files
        gofile    https://gofile.io     no size limit
        all                             every service above

  -n, --name NAME
      File or archive name. It can not contain "/".
      Single file: used exactly as typed; include the extension.
      Archive: ".7z" is added if missing
      Default: the name of the file. For archives, the name of the first
      file without its extension, or the name of the folder.

  -a, --archive
      Compress/encrypt into .7z before the upload. Gets a
      random 32 char password; also hides the file names.
      Archive is created next to the first file and deleted at the end
      Default: off for a single file, always on for several files or a folder

Exit status:
  0  every upload finished
  1  something failed; links of the uploads that finished are still copied

Examples:
  uploader.sh video.mkv
      Upload to tmp0 and keep the name
  uploader.sh -s gofile,temp -n clip.mkv video.mkv
      Upload to two services as clip.mkv
  uploader.sh -a secret.pdf
      Upload secret.7z, protected with a password
  uploader.sh -s all -n my_files photos/ notes.txt
      Upload my_files.7z, with the folder and the file in it, to every service
```

## TUI-Based File Manager Integration

[uload.webm](https://github.com/user-attachments/assets/b69b41dd-7800-4e68-aeee-99d9b83e4722)

