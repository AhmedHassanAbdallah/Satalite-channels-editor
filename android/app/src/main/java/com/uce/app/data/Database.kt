package com.uce.app.data

import android.content.Context
import androidx.room.Dao
import androidx.room.Database
import androidx.room.Entity
import androidx.room.ForeignKey
import androidx.room.Index
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.PrimaryKey
import androidx.room.Query
import androidx.room.Room
import androidx.room.RoomDatabase
import androidx.room.Update
import kotlinx.coroutines.flow.Flow

/** One device = one project. */
@Entity(tableName = "projects")
data class ProjectEntity(
    @PrimaryKey(autoGenerate = true) val id: Long = 0,
    val name: String,
    val manufacturer: String = "",
    val model: String = "",
    val firmware: String = "",
    val formatId: String?,
    val notes: String = "",
    val createdAt: Long,
    val updatedAt: Long,
)

object VersionKind {
    /** The imported file(s) exactly as received. Never modified. */
    const val ORIGINAL = "ORIGINAL"

    /** A version written by an adapter and verified by re-reading it. */
    const val EDITED = "EDITED"
}

/** A snapshot of the device files; [manifest] lists the content-addressed blobs (see BundleManifest). */
@Entity(
    tableName = "file_versions",
    foreignKeys = [ForeignKey(entity = ProjectEntity::class, parentColumns = ["id"], childColumns = ["projectId"], onDelete = ForeignKey.CASCADE)],
    indices = [Index("projectId")],
)
data class FileVersionEntity(
    @PrimaryKey(autoGenerate = true) val id: Long = 0,
    val projectId: Long,
    val kind: String,
    val manifest: String,
    val totalBytes: Long,
    val fileCount: Int,
    val formatId: String?,
    val parentVersionId: Long?,
    /** Edit history summary ("Rename → X; Delete 2 channel(s)"). */
    val summary: String,
    val createdAt: Long,
)

/** Unknown-format sample kept for research (Unknown Format Analysis). */
@Entity(tableName = "sample_files", indices = [Index(value = ["sha256"], unique = true)])
data class SampleFileEntity(
    @PrimaryKey(autoGenerate = true) val id: Long = 0,
    val fileName: String,
    val sha256: String,
    val size: Long,
    val fingerprint: String,
    val detectedFormat: String?,
    val manufacturer: String = "",
    val model: String = "",
    val notes: String = "",
    val report: String,
    val addedAt: Long,
)

@Dao
interface ProjectDao {
    @Query("SELECT * FROM projects ORDER BY updatedAt DESC")
    fun observeAll(): Flow<List<ProjectEntity>>

    @Query("SELECT * FROM projects WHERE id = :id")
    fun observe(id: Long): Flow<ProjectEntity?>

    @Query("SELECT * FROM projects WHERE id = :id")
    suspend fun get(id: Long): ProjectEntity?

    @Insert
    suspend fun insert(project: ProjectEntity): Long

    @Update
    suspend fun update(project: ProjectEntity)

    @Query("DELETE FROM projects WHERE id = :id")
    suspend fun delete(id: Long)
}

@Dao
interface FileVersionDao {
    @Query("SELECT * FROM file_versions WHERE projectId = :projectId ORDER BY createdAt DESC, id DESC")
    fun observeForProject(projectId: Long): Flow<List<FileVersionEntity>>

    @Query("SELECT * FROM file_versions WHERE projectId = :projectId ORDER BY createdAt ASC, id ASC")
    suspend fun forProject(projectId: Long): List<FileVersionEntity>

    @Query("SELECT * FROM file_versions WHERE id = :id")
    suspend fun get(id: Long): FileVersionEntity?

    @Query("SELECT manifest FROM file_versions")
    suspend fun allManifests(): List<String>

    @Insert
    suspend fun insert(version: FileVersionEntity): Long
}

@Dao
interface SampleDao {
    @Query("SELECT * FROM sample_files ORDER BY addedAt DESC")
    fun observeAll(): Flow<List<SampleFileEntity>>

    @Query("SELECT * FROM sample_files")
    suspend fun all(): List<SampleFileEntity>

    @Insert(onConflict = OnConflictStrategy.IGNORE)
    suspend fun insert(sample: SampleFileEntity): Long

    @Update
    suspend fun update(sample: SampleFileEntity)

    @Query("DELETE FROM sample_files WHERE id = :id")
    suspend fun delete(id: Long)

    @Query("SELECT sha256 FROM sample_files")
    suspend fun allHashes(): List<String>
}

@Database(entities = [ProjectEntity::class, FileVersionEntity::class, SampleFileEntity::class], version = 1, exportSchema = true)
abstract class UceDatabase : RoomDatabase() {
    abstract fun projects(): ProjectDao
    abstract fun versions(): FileVersionDao
    abstract fun samples(): SampleDao

    companion object {
        fun create(context: Context): UceDatabase =
            Room.databaseBuilder(context, UceDatabase::class.java, "uce.db").build()
    }
}
