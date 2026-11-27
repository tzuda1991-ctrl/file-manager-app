# File Manager App 📁

A modern, Material Design 3 file manager app built with Flutter for Android.

## Features

- 📂 **Browse** - Navigate through files and folders with breadcrumb navigation
- 📋 **Copy & Paste** - Copy files/folders and paste them anywhere
- 📦 **Move** - Move files/folders to a different location
- ✏️ **Rename** - Rename files and folders
- 🗑️ **Delete** - Delete files and folders with confirmation
- 🔍 **Search** - Search files in current directory (with recursive option)
- 📊 **Sort** - Sort by name, size, date, or type
- 👁️ **Hidden Files** - Toggle hidden files visibility
- 📤 **Share** - Share files with other apps
- 📱 **Open** - Open files with default app
- ℹ️ **Properties** - View file/folder details (size, dates, permissions)
- 📁 **New Folder** - Create new folders
- 🌙 **Dark Mode** - Automatic light/dark theme based on system settings

## Supported Android Versions

- **Minimum**: Android 9 (Pie) - API 28
- **Target**: Android 14 - API 34

## Build

### Using GitHub Actions (Recommended)

1. Push this code to a GitHub repository
2. GitHub Actions will automatically build the APK on push to `main`
3. Download the APK from the **Actions** tab → **Artifacts**

### Locally

```bash
flutter pub get
flutter build apk --debug    # Debug APK
flutter build apk --release  # Release APK
```

## Project Structure

```
lib/
├── main.dart                          # App entry point
├── providers/
│   └── file_manager_provider.dart     # State management (ChangeNotifier)
├── screens/
│   ├── file_manager_screen.dart       # Main file browser screen
│   └── search_screen.dart             # File search screen
├── utils/
│   ├── file_utils.dart                # File utilities (icons, sizes, MIME types)
│   └── permission_helper.dart         # Storage permission handler
└── widgets/
    ├── file_list_item.dart            # File/folder list item
    ├── file_options_dialog.dart       # File actions bottom sheet
    ├── new_folder_dialog.dart         # New folder dialog
    ├── path_breadcrumb.dart           # Breadcrumb navigation
    ├── rename_dialog.dart             # Rename dialog
    └── sort_dialog.dart               # Sort options dialog
```

## Permissions

- `READ_EXTERNAL_STORAGE` - For Android 9-10
- `WRITE_EXTERNAL_STORAGE` - For Android 9-10
- `MANAGE_EXTERNAL_STORAGE` - For Android 11+

## License

MIT
