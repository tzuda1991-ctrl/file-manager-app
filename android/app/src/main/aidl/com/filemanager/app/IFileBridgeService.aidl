package com.filemanager.app;

interface IFileBridgeService {
    void destroy() = 16777114;
    void exit();
    int fetchUid();
    String listDirPage(String path, boolean showHidden, int offset, int limit);
    String statPath(String path);
    boolean exists(String path);
    boolean isDirectory(String path);
    boolean mkdirs(String path);
    boolean deletePath(String path);
    boolean renamePath(String oldPath, String newPath);
    boolean copyPath(String srcPath, String destPath);
    boolean movePath(String srcPath, String destPath);
    String searchFiles(String basePath, String query, boolean recursive, int limit);
}
